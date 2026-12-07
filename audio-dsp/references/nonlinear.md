# Nonlinearities and aliasing

Linear processors obey superposition: 1 kHz in, only 1 kHz out. Saturation, tube/tape models, clipping and folding
create harmonics at 2f0, 3f0, …; every harmonic above Nyquist folds back to `|k·f0 − round(k·f0/fs)·fs|`.

Example — 10 kHz through odd `tanh` at 44.1 kHz: 3f0 = 30 kHz → 14.1 kHz; 5f0 = 50 kHz → 5.9 kHz (vocal presence
band); 7f0 = 70 kHz → 18.2 kHz. All inharmonic: that is the "brittle digital distortion" sound.

**Rule:** every nonlinear stage needs (1) an explicit anti-aliasing strategy, (2) an overflow-proof formulation,
(3) intentional output scaling, and (4) a sample-rate-invariant DC blocker if the curve is asymmetric.

## Oversampling

Upsample by M ∈ {2, 4, 8}, apply the nonlinearity, low-pass, decimate. Harmonics up to `M·fs/2` stay above the audio
band and are removed before decimation.

- **Minimum-phase polyphase IIR half-bands (HIIR-style)**: very cheap, tiny latency, no pre-ringing, mild phase
  dispersion near Nyquist. Default for drums, transient material, live tracking.
- **Linear-phase FIR half-bands**: flat group delay (phase-critical parallel/mastering chains) at the cost of more
  latency and symmetric pre-ringing before sharp transients.
- Factor: mild soft clipping 2–4×; hard clipping, fuzz, folding 4–8×.
- Report the resampler's latency and align the dry path.

Polyphase half-band pitfalls:
- First-order allpass `H(z) = (c + z⁻¹)/(1 + c·z⁻¹)` has DC group delay `(1−c)/(1+c)`: **smaller c is a longer delay**.
  Agents invert this and put the extra one-sample delay on the already-slower branch, producing a ≈ −24 dB passband
  notch at fs/4 and ≈ 0 dB stopband rejection.
- Cascading 2× → 4×: run all 2× samples through one stage-2 resampler instance; never split even/odd samples across two
  instances.
- Verify every custom resampler with a passband sweep (±0.5 dB from DC to 0.4·fs) and an aliasing test
  (`dsp_harness.py gen alias`).

## First-order antiderivative anti-aliasing (ADAA1)

Treat the input as a linear ramp between samples and average the nonlinearity analytically over it:

```
y[n] = (F1(x[n]) − F1(x[n−1])) / (x[n] − x[n−1])     if |x[n] − x[n−1]| > ε
y[n] = f((x[n] + x[n−1]) / 2)                         otherwise          (ε ≈ 1e-6 in double)
```

where `F1' = f`. The ε branch avoids 0/0 cancellation when consecutive samples are nearly equal.

**Overflow trap:** for `f = tanh`, the textbook `F1(x) = ln(cosh x)` overflows in float for |x| > ~89 (`cosh → inf`,
`inf − inf → NaN`), and the NaN lives forever in downstream state. Use the algebraically identical, overflow-free form:

`ln(cosh x) = |x| + ln(1 + e^(−2|x|)) − ln 2`

```cpp
inline double adaaTanhF1(double x) noexcept {
    const double ax = std::abs(x);
    return ax + std::log1p(std::exp(-2.0 * ax)) - 0.693147180559945309417; // ln 2
}
```

ADAA1 output is centred between samples n−1 and n: **half a sample of group delay**, and a high-frequency roll-off
that is not mild. In the near-linear region (low level or low drive) ADAA1 of any smooth f reduces exactly to the
two-tap average `(x[n] + x[n−1])/2`, so `|H(f)| = |cos(π f / fs_rate)|` where `fs_rate` is the rate ADAA runs at:

| ADAA rate (48 kHz host) | 10 kHz | 15 kHz | 20 kHz |
|---|---|---|---|
| 1× | −2.0 dB | −5.1 dB | −11.7 dB |
| 2× | −0.5 dB | −1.1 dB | −2.0 dB |
| 4× | −0.1 dB | −0.3 dB | −0.5 dB |

So base-rate ADAA1 audibly dulls the top end even at "clean" settings, and a dry/wet mix with an undelayed dry path
adds a half-sample comb on top. Run ADAA at 2× or more (then the half sample is a quarter sample or less at the host
rate, and the oversampling filters' latency dominates), compensate the roll-off if it matters, and align the dry path
to the *measured* total latency. 2× oversampling + ADAA1 is a cheap, strong combination at moderate drive. It is not a substitute for real oversampling under heavy drive on bright material: measured on
`tanh(4x)` with a 13.3 kHz tone at 48 kHz, 2× + ADAA1 left a −52 dBFS alias where 8× oversampling reached −100 dBFS
(`verification.md`, calibration table). Measure at the drive settings you ship. If un-oversampled ADAA1 is mixed with
dry signal, align dry with a half-sample allpass or document the comb.

Keep the ADAA state (`xPrev`) per channel, and reset it with the rest of the state.

## Level normalisation

- `tanh(g·x)/g` keeps small-signal slope 1 but caps output at 1/g — at g = 8, loud material drops 18 dB.
- `tanh(g·x)/tanh(g)` keeps full-scale peaks near ±1 while saturating lower levels progressively. Its small-signal gain
  is `g/tanh(g)`; document it or add an output-trim curve so "more drive" doesn't just mean "louder".

## Fast approximations

The Padé tanh `x·(27 + x²)/(27 + 9x²)` reaches exactly ±1 with zero slope at |x| = 3, then turns *back up*
(1.016 at 4.5, diverging like x/9). Clamp the input to |x| ≤ 3 — clamping at ±4.5 overshoots and creates a step,
leaving it unclamped breaks limiting entirely.

For any piecewise curve or knee, check monotonicity, boundedness and C¹ continuity at every joint. Example:
`t + (1−t)·tanh((x−t)/s)` joins a linear segment smoothly at x = t only when `s = 1 − t`.

## DC blocking

Asymmetric curves (tubes, diodes, biased tape) create even harmonics and DC. Follow them with a 1-pole DC blocker,
f_c ≈ 5–10 Hz:

`y[n] = x[n] − x[n−1] + R·y[n−1]`, `R = exp(−2π·f_c/fs)`

The exponential form keeps R strictly inside (0, 1) at every rate; the linear approximation `1 − 2π·f_c/fs` doesn't.
Recompute R in `prepare`.

## Checklist for a saturator

1. Curve chosen and normalised; small-signal gain documented.
2. Anti-aliasing: factor and filter type, latency reported, dry aligned.
3. ADAA (if used) uses the overflow-free F1, has the ε branch, per-channel state.
4. Inputs finite-checked or clamped per spec; no NaN path.
5. DC blocker if asymmetric.
6. Drive, mix, output smoothed per sample.
7. Measured: `gen alias` → spurs ≤ −70 dBFS (run it on the un-anti-aliased version first and confirm it *fails* — that
   proves the test can catch the bug), `gen steps` → curve and headroom as specified, `blocksize`, `chaos`.
