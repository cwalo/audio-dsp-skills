# Dynamics: compressors, limiters, gates, envelope followers

A compressor measures level, computes gain reduction and multiplies. Each step has continuity, perception and
stereo-image pitfalls.

## Signal flow

- Nothing nonlinear sits between the input and the detector unless the spec says so. A clipper ahead of the detector
  crushes the peaks it should react to: ratios stop matching the spec and output is capped. `gen steps` catches this
  immediately (output stops rising above a ceiling).
- Make-up gain, output trim and any saturation come *after* gain reduction, in the order written in the spec.

## Ballistics

1. **Pick one attack/release convention and document it.** Hardware manuals variously mean 10–90 %, 0–63.2 % or
   "10 dB of change". Default to the exponential one-pole: `α = exp(−1/(τ·fs))`, with τ clamped ≥ 1e-4 s so zero
   attack doesn't divide by zero.
2. **Smooth gain reduction in dB.** Smoothing linear gain gives kinked, harsh release from deep reduction; smoothing
   in dB gives exponential, musical recovery.
3. Detector choice (peak vs RMS, window length) is part of the spec; RMS of a sine is 3.01 dB below its peak, so
   thresholds mean different things for each.

Typical structure (per sample):

```
d      = detector(x)                      // linked across channels; see below
d_dB   = 20·log10(max(d, 1e-9))
gr_dB  = staticCurve(d_dB) − d_dB         // ≤ 0
coeff  = (gr_dB < env_dB) ? attackCoeff : releaseCoeff    // more reduction = attack
env_dB = coeff·env_dB + (1 − coeff)·gr_dB
gain   = 10^((env_dB + makeup_dB)/20)
y      = x_delayed · gain
```

## Quadratic soft knee (C¹ continuous)

Threshold T, ratio R, knee width W > 0 (all dB):

```
x < T − W/2          : y = x
|x − T| ≤ W/2        : y = x + (1/R − 1)·(x − T + W/2)² / (2W)
x > T + W/2          : y = T + (x − T)/R
```

At `x = T − W/2` the middle branch equals x with slope 1; at `x = T + W/2` it equals `T + W/(2R)` with slope 1/R —
value and slope are continuous. A hard knee has a slope discontinuity at T that audibly distorts sustained notes
hovering at threshold.

Limiters: R → ∞ (`1/R = 0`). Downward expanders work below threshold instead: `y = T + (x − T)·E` for x < T with
expansion ratio E > 1 (knee mirrored the same way). Gates add hysteresis (separate open/close thresholds) and a hold
time so they don't chatter.

## Sidechain, lookahead, stereo

- **Sidechain HPF (60–150 Hz)** so sub-bass doesn't pump the bus. Make it optional if the spec says so, and keep it
  in the detector path only.
- **True lookahead**: delay the *audio* path by `N_la` samples (1–5 ms, converted from ms with fs), feed the
  *undelayed* signal into a sliding-window maximum over the last `N_la` samples, and report `N_la` as latency. Without
  the window maximum, the limiter starts releasing before the transient leaves the delay line. Don't rescan the
  window each sample (`O(N_la)`, e.g. 480 iterations/sample at 192 kHz / 2.5 ms); use a monotonic deque (fixed
  power-of-two ring of (index, value), pop smaller values from the back on push, pop expired indices from the front)
  for amortised O(1). Size it for 192 kHz in `prepare`.
- **Stereo linking by default.** Unlinked: a hard-left snare ducks only the left channel and the image lurches right on
  every hit. Linked detector: peak-link `d = max(|L|, |R|)` or energy-link `d = sqrt((L² + R²)/2)`, then apply the same
  gain to both channels. Offer dual-mono or M/S only as explicit modes; for M/S use orthonormal
  `M = (L+R)/√2`, `S = (L−R)/√2` (and its inverse), and test mono-in/stereo-out layouts.

## Verification

- `gen steps` / `measure steps --expect compressor --threshold T --ratio R --knee W [--makeup M] --detector peak|rms`:
  static curve within ±0.2 dB from −60 to +18 dBFS, and no ceiling unless specified. Use step lengths several times
  the release time so each step settles (`--step-ms`).
- `null` at neutral settings (ratio 1, or threshold above any input) against the dry input at the reported latency.
- `blocksize` with broadband material; `clicks` while sweeping threshold/ratio/attack/release; `chaos`.
- Stereo: feed a left-only transient and confirm both channels receive identical gain reduction when linked.
