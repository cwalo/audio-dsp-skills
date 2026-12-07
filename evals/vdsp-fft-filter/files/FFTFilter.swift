import Accelerate

/// Linear-phase FIR filter (1023 taps) applied with FFT overlap-add, for use inside an AVAudioSourceNode render block.
/// Mono, in place, any frameCount. Latency: 512 (FIFO) + 511 (kernel centre) = 1023 frames.
/// Modes: flat (pass-through, for A/B) and low cut (windowed-sinc high-pass).
/// setFlat()/setLowCut() rebuild the kernel and must be called off the render thread while not rendering.
final class FFTFilter {
    static let fftSize = 1024
    static let hop = 512
    static let taps = 1023
    static let latencyFrames = hop + (taps - 1) / 2

    private let log2n = vDSP_Length(10)
    private let setup: FFTSetup
    private let sampleRate: Double

    // All buffers preallocated; nothing is allocated in process().
    private let kernelRe = UnsafeMutablePointer<Float>.allocate(capacity: fftSize / 2)
    private let kernelIm = UnsafeMutablePointer<Float>.allocate(capacity: fftSize / 2)
    private let specRe = UnsafeMutablePointer<Float>.allocate(capacity: fftSize / 2)
    private let specIm = UnsafeMutablePointer<Float>.allocate(capacity: fftSize / 2)
    private let frame = UnsafeMutablePointer<Float>.allocate(capacity: fftSize)
    private let inFifo = UnsafeMutablePointer<Float>.allocate(capacity: hop)
    private let outFifo = UnsafeMutablePointer<Float>.allocate(capacity: hop)
    private let overlap = UnsafeMutablePointer<Float>.allocate(capacity: hop)
    private var fifoPos = 0

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        inFifo.initialize(repeating: 0, count: Self.hop)
        outFifo.initialize(repeating: 0, count: Self.hop)
        overlap.initialize(repeating: 0, count: Self.hop)
        frame.initialize(repeating: 0, count: Self.fftSize)
        setFlat()
    }

    deinit {
        vDSP_destroy_fftsetup(setup)
        for p in [kernelRe, kernelIm, specRe, specIm, frame, inFifo, outFifo, overlap] { p.deallocate() }
    }

    func setFlat() {
        var h = [Float](repeating: 0, count: Self.taps)
        h[(Self.taps - 1) / 2] = 1
        setKernel(h)
    }

    /// Windowed-sinc high-pass: delta minus a Blackman-windowed low-pass.
    func setLowCut(cutoffHz: Double) {
        let m = Self.taps, c = (m - 1) / 2
        let fc = min(max(cutoffHz, 10), 0.45 * sampleRate) / sampleRate
        var h = [Float](repeating: 0, count: m)
        for n in 0..<m {
            let k = Double(n - c)
            let sinc = k == 0 ? 2 * fc : sin(2 * .pi * fc * k) / (.pi * k)
            let w = 0.42 - 0.5 * cos(2 * .pi * Double(n) / Double(m - 1)) + 0.08 * cos(4 * .pi * Double(n) / Double(m - 1))
            h[n] = Float(-sinc * w)
        }
        h[c] += 1
        setKernel(h)
    }

    private func setKernel(_ h: [Float]) {
        var padded = h + [Float](repeating: 0, count: Self.fftSize - h.count)
        var split = DSPSplitComplex(realp: kernelRe, imagp: kernelIm)
        padded.withUnsafeMutableBufferPointer { p in
            p.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: Self.fftSize / 2) {
                vDSP_ctoz($0, 2, &split, 1, vDSP_Length(Self.fftSize / 2))
            }
        }
        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
        // vDSP's forward real FFT returns 2x the DFT; take that out of the kernel once, here.
        var half: Float = 0.5
        vDSP_vsmul(kernelRe, 1, &half, kernelRe, 1, vDSP_Length(Self.fftSize / 2))
        vDSP_vsmul(kernelIm, 1, &half, kernelIm, 1, vDSP_Length(Self.fftSize / 2))
    }

    func process(_ buffer: UnsafeMutablePointer<Float>, frameCount: Int) {
        for i in 0..<frameCount {
            inFifo[fifoPos] = buffer[i]
            buffer[i] = outFifo[fifoPos]
            fifoPos += 1
            if fifoPos == Self.hop {
                processFrame()
                fifoPos = 0
            }
        }
    }

    private func processFrame() {
        let half = Self.fftSize / 2
        // Zero-padded frame: 512 new samples followed by 512 zeros.
        frame.update(from: inFifo, count: Self.hop)
        (frame + Self.hop).update(repeating: 0, count: Self.fftSize - Self.hop)

        var spec = DSPSplitComplex(realp: specRe, imagp: specIm)
        var kern = DSPSplitComplex(realp: kernelRe, imagp: kernelIm)
        frame.withMemoryRebound(to: DSPComplex.self, capacity: half) {
            vDSP_ctoz($0, 2, &spec, 1, vDSP_Length(half))
        }
        vDSP_fft_zrip(setup, &spec, 1, log2n, FFTDirection(FFT_FORWARD))
        vDSP_zvmul(&spec, 1, &kern, 1, &spec, 1, vDSP_Length(half), 1)   // spectrum x kernel
        vDSP_fft_zrip(setup, &spec, 1, log2n, FFTDirection(FFT_INVERSE))
        frame.withMemoryRebound(to: DSPComplex.self, capacity: half) {
            vDSP_ztoc(&spec, 1, $0, 2, vDSP_Length(half))
        }
        var scale = 1 / Float(Self.fftSize)                             // inverse FFT needs 1/N
        vDSP_vsmul(frame, 1, &scale, frame, 1, vDSP_Length(Self.fftSize))

        // Overlap-add: first half plus the previous tail goes out; second half is the new tail.
        vDSP_vadd(frame, 1, overlap, 1, outFifo, 1, vDSP_Length(Self.hop))
        overlap.update(from: frame + Self.hop, count: Self.hop)
    }
}
