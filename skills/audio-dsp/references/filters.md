# Filters that stay stable under modulation, and parameter smoothing

## Why not the cookbook biquad everywhere

The RBJ Audio EQ Cookbook biquad in Direct Form I/II, `y = b0 x + b1 x1 + b2 x2 − a1 y1 − a2 y2`, is fine for a static
EQ band (prefer Transposed Direct Form II). Under LFO, envelope or fast automation it clicks, rings or blows up: its
delay registers hold past values scaled by the *previous* coefficients, so a coefficient jump while those registers
hold energy produces a transient.

## TPT / ZDF state-variable filter (Zavalishin, Simper/Cytomic)

Trapezoidal discretisation of the analog two-integrator SVF with the zero-delay feedback loop solved algebraically.
Stable for all static `fc ∈ (0, fs/2)`, `Q > 0`; well-behaved under fast modulation; gives LP, BP and HP at once.

Coefficients (clamp `fc` to `[5 Hz, 0.49·fs]` **before** `tan`):

```
g  = tan(π · fc / fs)
k  = 1 / Q
a1 = 1 / (1 + g·(g + k))
a2 = g · a1
a3 = g · a2
```

Per sample, input v0, states s1, s2:

```
v3 = v0 − s2
v1 = a1·s1 + a2·v3          // bandpass
v2 = s2 + a2·s1 + a3·v3     // lowpass
hp = v0 − k·v1 − v2         // highpass
s1 = 2·v1 − s1
s2 = 2·v2 − s2
```

Other responses from the same outputs: notch = `v0 − k·v1` (lp + hp), peak = `2·v2 − v0 + k·v1` (lp − hp),
allpass = `v0 − 2·k·v1`, unity-peak bandpass = `k·v1`.

```cpp
struct ZdfSvf {
    double s1 = 0, s2 = 0, a1 = 0, a2 = 0, a3 = 0, k = 1;
    void setParams(double cutoffHz, double q, double fs) noexcept {
        const double fc = std::clamp(cutoffHz, 5.0, 0.49 * fs);
        const double g  = std::tan(3.14159265358979323846 * fc / fs);
        k  = 1.0 / std::max(q, 0.05);
        a1 = 1.0 / (1.0 + g * (g + k));
        a2 = g * a1;
        a3 = g * a2;
    }
    double lowpass(double v0) noexcept {
        const double v3 = v0 - s2;
        const double v1 = a1 * s1 + a2 * v3;
        const double v2 = s2 + a2 * s1 + a3 * v3;
        s1 = 2 * v1 - s1;
        s2 = 2 * v2 - s2;
        return v2;
    }
    void reset() noexcept { s1 = s2 = 0; }
};
```


(C++ here and throughout; translate idiomatically — `languages/` has per-language notes.)

Notes:
- Keep state in **double** for low cutoffs and high Q; audio I/O can stay float.
- One filter instance per channel. Sharing state across channels collapses stereo.
- Exact digital LP magnitude for checking: `|H(f)| = |1 / (1 − w² + j·w/Q)|`, `w = tan(π f/fs) / g`. A test can sweep
  sines through the filter and compare against this curve.
- With heavy resonance under very fast modulation, clamp Q to a sane range and smooth the cutoff.
- When cutoff is modulated per sample you pay one `tan` per sample per channel. That is usually acceptable; if
  profiling says otherwise, use a polynomial/table approximation of `tan` with known error, not a cheaper filter
  topology.

## Parameter smoothing and zipper noise

Hosts deliver parameter changes per block or as coarse automation steps. Applying them as steps creates zipper noise
(a stair-step buzz) and makes output depend on block size.

One-pole smoother, sample-rate invariant:

```
α = exp(−1 / (τ · fs))          // τ = 5–20 ms; reaches 63.2 % of the target after τ seconds
y[n] = α·y[n−1] + (1 − α)·target
```

- Clamp τ ≥ 1e-4 s so "zero" times don't divide by zero; recompute α when fs changes.
- Smooth **cutoff in log/octave space** (or smooth log2(fc) then exponentiate) so sweeps are perceptually even.
- Smooth gain in dB for long ramps, or linear for short (< 20 ms) declicking — be consistent.
- Snap the smoother to the target on `reset()`/initial `prepare()` so the plugin doesn't sweep from 0 at load.
- For sample-accurate automation, split the block at event offsets and update the target there
  (`timing-midi-state.md`).
- Recompute derived coefficients from the *smoothed* value inside the sample loop; computing them once per block from
  the target defeats the smoothing.
