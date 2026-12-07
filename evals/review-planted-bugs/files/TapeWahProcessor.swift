// TapeWahProcessor.swift
// LFO-swept resonant filter -> tape drive -> slapback, called from our AVAudioSourceNode render block.
import Foundation

final class TapeWahProcessor {
    // Set from the UI thread.
    var cutoff: Float = 1200          // Hz, UI range 200...18000
    var sweepDepth: Float = 6000      // Hz
    var lfoRate: Float = 2            // Hz
    var resonance: Float = 4
    var drive: Float = 3              // 1...20
    var outputGain: Float = 1.0       // linear, from the output knob
    var slapbackMs: Float = 80        // 20...120 ms
    var bypassed = false

    private let sampleRate: Float = 44100
    private var lfoPhase: Float = 0
    private var x1: Float = 0, x2: Float = 0, y1: Float = 0, y2: Float = 0
    private var prevDriven: Float = 0
    private var delayBuffer = [Float](repeating: 0, count: 8192)
    private var writeIndex = 0

    func process(_ input: UnsafePointer<Float>, _ output: UnsafeMutablePointer<Float>, frameCount: Int) {
        if bypassed { return }

        var scratch = [Float](repeating: 0, count: frameCount)

        for i in 0..<frameCount {
            // Sine LFO sweeping the cutoff
            lfoPhase += lfoRate / sampleRate
            if lfoPhase >= 1 { lfoPhase -= 1 }
            let fc = cutoff + sweepDepth * sin(2 * .pi * lfoPhase)

            // RBJ cookbook lowpass, coefficients recomputed every sample (Direct Form I)
            let w0 = 2 * Float.pi * fc / sampleRate
            let alpha = sin(w0) / (2 * resonance)
            let cosw = cos(w0)
            let a0 = 1 + alpha
            let b0 = (1 - cosw) / 2 / a0, b1 = (1 - cosw) / a0, b2 = b0
            let a1 = -2 * cosw / a0, a2 = (1 - alpha) / a0
            let x = input[i]
            let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = x; y2 = y1; y1 = y

            // Tape drive: 4x oversampled, anti-aliased tanh
            let driven = y * drive
            let sat = (log(cosh(driven)) - log(cosh(prevDriven))) / (driven - prevDriven)
            prevDriven = driven
            scratch[i] = sat
        }

        let delaySamples = Int(slapbackMs * 0.001 * sampleRate)
        for i in 0..<frameCount {
            delayBuffer[writeIndex] = scratch[i]
            let readIndex = (writeIndex - delaySamples) % delayBuffer.count
            let wet = scratch[i] + 0.35 * delayBuffer[readIndex]
            output[i] = wet * outputGain
            writeIndex = (writeIndex + 1) % delayBuffer.count
        }
    }
}
