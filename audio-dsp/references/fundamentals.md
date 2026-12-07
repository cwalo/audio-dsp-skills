# Fundamentals: digital audio as numbers

## Time and headroom

- Sample n is at time `t = n / fs`; sample spacing `Ts = 1/fs` (20.83 µs at 48 kHz). Every time constant, cutoff,
  oscillator increment and delay length depends on `fs`, so code that hardcodes 44100 or 48000 is wrong by
  construction.
- In float processing ±1.0 is 0 dBFS, but there is no ceiling there: float32 reaches ~3.4e38 with ~24 bits of mantissa
  (~144 dB instantaneous range). Mix buses routinely run at +6 to +12 dBFS before the master limiter. Preserve that
  headroom unless the spec asks for saturation or limiting.

## Frequency, phase accumulators, Nyquist

- Period in samples `P = fs / f0` is rarely an integer (440 Hz at 48 kHz → 109.09), so oscillators use a normalised
  phase accumulator: `φ[n] = (φ[n-1] + f0/fs) mod 1`, `x[n] = sin(2π φ[n])`. Keep φ in double if notes are long.
- Only frequencies up to Nyquist `fN = fs/2` are representable. Anything above folds back:

  `f_alias = | f_h − k·fs |`, `k = round(f_h / fs)`

  Example: 30 kHz at 48 kHz → k = 1 → 18 kHz. After sampling it is indistinguishable from a real 18 kHz tone, and it
  is *inharmonic* relative to the source — that is why aliasing sounds harsh.

## Decibels and level units

`G_dB = 20·log10(G)`, `G = 10^(G_dB/20)` for amplitude; `10·log10` for power. Doubling amplitude is +6.02 dB; doubling
power is +3.01 dB. Agents routinely mix these up in equal-power crossfades, RMS detectors and makeup gain.

| dB | linear amplitude | note |
|---:|:--|:--|
| +12.04 | 4.0 | 16× power |
| +6.02 | 2.0 | 4× power |
| +3.01 | 1.414 | 2× power (uncorrelated stereo sum; equal-power pan centre = −3 dB each side) |
| 0 | 1.0 | unity |
| −6.02 | 0.5 | |
| −20 | 0.1 | |
| −60 | 0.001 | RT60 decay threshold |

Units are not interchangeable:
- **dBFS** — sample amplitude relative to 1.0.
- **dBTP** (true peak) — inter-sample peak estimated by oversampling (typically 4×); can exceed dBFS sample peak.
- **LUFS** — K-weighted integrated loudness over time (ITU-R BS.1770). A delivery spec in dBTP or LUFS says nothing
  about where an internal stage may clip.

## Phase, delay and comb filtering

Delaying by D samples gives a linear phase shift `φ(f) = −2π f D / fs`. Mixing a signal 50/50 with a copy delayed by
D (e.g. a wet path whose latency wasn't compensated):

`|H(f)| = |cos(π f D / fs)|`

Notches wherever `π f D / fs` is an odd multiple of π/2. D = 1 → −6 dB at fs/3 and a null at Nyquist; D = 4 at 48 kHz
→ notches at 6 and 18 kHz. Parallel-path alignment must be sample-exact.

## Impulse response, convolution, LTI limits

- For a linear time-invariant (LTI) system, the impulse response `h[n]` characterises it fully:
  `y[n] = Σ h[k]·x[n−k]`, and its DTFT is the frequency response (magnitude + phase).
- FIR filters are always stable and can be exactly linear-phase. IIR filters (feedback on past outputs) are cheap and
  steep, but have nonlinear phase and become unstable if a pole leaves the unit circle.
- The IR ↔ frequency response equivalence holds **only for LTI systems**. Compressors (level-dependent), saturators
  (create harmonics), chorus and auto-filters (time-varying) cannot be validated by an impulse response or a single
  sweep. Use the measurements in `verification.md`.

## The contract

Every stateful block carries hidden memory (integrators, envelopes, delay rings, phase). Before approving one, write
down: inputs, outputs, persistent state, sample-rate dependencies, latency, and which invariants it must satisfy —
linearity, time invariance, causality, BIBO stability, determinism (same state + input + event timestamps → same
output). If you can't state the contract you can't audit the code.
