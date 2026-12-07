# FFT, convolution and spectral processing

In the frequency domain the bugs are loud: a missing 1/N makes output `20·log10(N)` dB too hot (+60 dB at N = 1024),
and a misaligned overlap buffer clicks periodically.

## DFT and scaling

`X[k] = Σ x[n]·e^(−j2πkn/N)`, `x[n] = (1/N)·Σ X[k]·e^(+j2πkn/N)`, bin spacing `Δf = fs/N`.

Never assume a library applies 1/N on the inverse. Check the convention and write it next to the call:
- **FFTW**: unnormalised both ways; forward→inverse multiplies by N.
- **Apple Accelerate vDSP** (`vDSP_fft_zrip`, `vDSP.FFT`): the real forward transform returns **2×** the mathematical
  DFT, the inverse is unscaled, so a round trip multiplies by **2N**. The real-FFT output is *packed*: `realp[0]` holds
  DC and `imagp[0]` holds the Nyquist bin (both real). Unpack before treating `imagp[0]` as a phase. `vDSP.DFT` /
  `vDSP_DFT_Execute` have their own documented scale — check, don't guess.
- **numpy `np.fft`**: `ifft`/`irfft` apply 1/N by default (`norm="backward"`).
- **FFTW, PFFFT, KissFFT, rustfft/realfft**: unnormalised both ways; forward→inverse multiplies by N.
- **Anything else** (JUCE `dsp::FFT`, PocketFFT C++ with its explicit scale argument, GPU FFTs): read its docs for
  both directions.

Prove the convention with a test: forward→inverse of random noise must return the input to ≤ 1e-6 after your scaling.

## Three recurring errors

1. **Zero-padding is not resolution.** It interpolates the spectrum onto a finer grid; separating two close tones
   depends on observation length and the window's main-lobe width.
2. **Leakage.** The DFT assumes the frame repeats; edge discontinuities smear energy across all bins. Taper with a
   window (Hann, Blackman–Harris). For measurements use Blackman–Harris (−92 dB sidelobes).
3. **Hermitian symmetry.** For real signals `X[N−k] = conj(X[k])`, and DC and Nyquist bins are purely real. Edit bins
   symmetrically (or use real-FFT APIs that only expose 0…N/2) or the inverse gains an imaginary part you'll discard,
   corrupting the result.

## STFT framing

Host block sizes (17, 64, 256…) are scheduling quanta, not analysis frames. Decouple with internal input/output rings,
frame size N and hop H; the STFT adds latency (typically N − H, or N depending on design) — report it and align dry.

Perfect reconstruction requires the weighted overlap-add (COLA) condition for analysis window `wa` and synthesis
window `ws`:

`Σ_m wa[n − mH]·ws[n − mH] = 1` for all n (after a constant normalisation)

The classic trap: Hann before the FFT *and* Hann after the IFFT at 50 % overlap sums sin⁴, not sin² → periodic
amplitude modulation at the hop rate. Valid choices:
- √Hann analysis + √Hann synthesis at 50 % overlap (sum = 1 with periodic windows).
- Hann + Hann at 75 % overlap (H = N/4): sum = 1.5 → scale by 2/3.
- Hann analysis only, no synthesis window, 50 % overlap (fine when you don't modify the spectrum much).

Use **periodic** (DFT-even) windows, not symmetric ones, or the sums ripple.

**First spectral test, always:** forward STFT → no-op → inverse STFT must null against the latency-aligned input to
≤ −120 dBFS (`dsp_harness.py measure null in.wav out.wav --expect-lag <latency>`). Only then add processing.

## Convolution

Direct convolution with a 2 s IR at 48 kHz is 96 000 MACs per sample. Fast convolution: `F{x*h} = F{x}·F{h}`.
Because the DFT convolves circularly, overlap-add pads each B-sample input block and the M-sample IR to
`N ≥ B + M − 1` and adds the overlapping tails. (Overlap-save is the alternative: keep the last M−1 input samples and
discard the first M−1 outputs.)

**Burst latency:** a single 2048-point FFT at B = 64 means 31 callbacks only buffer and the 32nd does all the work.
Average CPU looks like 5 %; that one callback blows the 1.33 ms deadline. Production engines use non-uniform
partitioned convolution (Gardner): small partitions matching the block size for the IR head (low/zero latency), and
progressively larger partitions (256, 1024, 4096, …) for the tail, whose FFT work is spread across callbacks or done
on a lower-priority worker with deadline slack. Uniform partitioned convolution (frequency-domain delay line) is the
simpler middle ground.

Load or change IRs off-thread, pre-transform the partitions there, and publish with release/acquire
(`realtime-and-topology.md`).

## Verification

- Identity null (above) before any processing.
- Convolution: compare against direct time-domain convolution on a short IR (≤ −100 dBFS residual), at several block
  sizes including primes.
- `blocksize` invariance with broadband material.
- Worst-case callback time (p99.9 / max), not average (`performance-and-shipping.md`).
