# Delay lines and fractional delay

Circular delays are easy until the delay length becomes fractional or time-varying (chorus, flanger, vibrato, tape
wow/flutter, pitch shifting, Doppler). The classic failure: modulation pulls the delay towards zero and the code
"fixes" it by dropping or duplicating samples. A dropped sample is a discontinuity with unbounded bandwidth — a click
plus broadband aliasing.

## Causal base delay

A real-time delay can't read the future (`D[n] ≥ 0`), and 4-point interpolation needs neighbours on both sides of the
read point. Centre the modulation on a fixed base delay:

`D_base ≥ D_swing + D_guard`, with `D_guard ≥ 2` samples for cubic interpolation.

- Never clamp `D[n]` to zero mid-swing; never drop samples to fake alignment.
- If the effect's dry signal is mixed in and must be time-aligned, `D_base` is latency: delay the dry path and report
  it to the host. (For chorus/flanger the dry is usually *meant* to be un-delayed; write down which in the spec.)
- Express modulation depth in milliseconds and convert with `fs`; never in samples.

## Interpolator choice

| Interpolator | Taps | Behaviour | Typical agent bug |
|---|---|---|---|
| Nearest | 1 | zipper noise and aliasing when modulated | `(int)delaySamples` |
| Linear | 2 | −3 dB at fs/4 when t = 0.5; dull/phasey on slow sweeps | used as the "good enough" default |
| Cubic Hermite (Catmull–Rom) | 4 | crisp, C¹, cheap — **the default** | off-by-one in the 4-sample window at the wrap |
| Thiran allpass | IIR 1–3 | flat magnitude | unstable/zippery under fast modulation; fine for static fractional tuning (waveguides) |

Worst case t = 0.5: linear `|H| = |cos(π f/fs)|`; cubic Hermite taps `[−1/16, 9/16, 9/16, −1/16]` give
`|H| = |9/8·cos(π f/fs) − 1/8·cos(3π f/fs)|` — much flatter.

Given y₋₁, y₀, y₁, y₂ and fraction t ∈ [0, 1) between y₀ and y₁:

```cpp
inline float cubicHermite(float ym1, float y0, float y1, float y2, float t) noexcept {
    const float c0 = y0;
    const float c1 = 0.5f * (y1 - ym1);
    const float c2 = ym1 - 2.5f * y0 + 2.0f * y1 - 0.5f * y2;
    const float c3 = 0.5f * (y2 - ym1) + 1.5f * (y0 - y1);
    return ((c3 * t + c2) * t + c1) * t + c0;
}
```

Reading a delay of D samples (D = integer part i + fraction t) from a ring written at `w` (the most recent sample):
the sample "D ago" lies between `w − i` and `w − i − 1`. With `y0 = buf[w − i]`, `y1 = buf[w − i − 1]`,
`ym1 = buf[w − i + 1]`, `y2 = buf[w − i − 2]`, interpolate with t. Note that `ym1` is *newer* than `y0` — which is why
D must be ≥ 1 (and ≥ 2 with guard) so `ym1` has already been written. Get the direction right once, then test it with
a pure delay against a known integer and half-integer delay.

## Ring buffer indexing

Size every ring to a power of two `N = 2^k > D_max + 4` and index with **unsigned** arithmetic and a mask:

```cpp
const uint32_t mask = static_cast<uint32_t>(buf.size() - 1);
const uint32_t idx  = (writeIdx - delayInt) & mask;   // unsigned wrap is well-defined
```

In most languages `%` keeps the dividend's sign (`(-1) % N == -1` in C, C++, Swift, Java, Rust's signed types), so a
negative difference reads out of bounds; unsigned types underflow or trap instead. Use wrapping unsigned
subtraction and the mask: branch-free, division-free, and correct in every language.

- Size `D_max` for the **highest supported sample rate** (192 kHz), in `prepare`, not on the audio thread. Lookahead,
  cabinet and delay buffers silently truncated at high rates are a common bug.
- On sample-rate change, recompute `D` in samples from milliseconds; don't keep stale sample counts.

## Checklist

1. Base delay ≥ swing + 2; depth/time in ms; latency reported if dry is aligned.
2. Cubic Hermite (or better) interpolation; delay time smoothed per sample (smooth the *time*, not the read index).
3. Power-of-two ring, unsigned mask, sized for 192 kHz in `prepare`.
4. Feedback paths: finite, denormal-flushed, and a limiter/saturator in the loop if feedback can exceed 1.
5. Measured: `clicks` while sweeping time/depth/rate across full range, `blocksize`, `chaos`, and a static-delay
   `null` against a reference delayed by the expected integer number of samples (expect ≤ −100 dBFS spurs).
