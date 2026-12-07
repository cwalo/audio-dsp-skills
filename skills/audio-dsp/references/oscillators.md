# Oscillators and band-limited synthesis

`float saw = 2*phase - 1;` aliases badly. A saw has harmonics at every k·f0 with amplitude 1/k — slow decay. At
f0 = 2 kHz / 48 kHz the 13th harmonic (26 kHz) is only −22 dB and folds to 22 kHz; higher ones fold all over the
band. Naive squares and pulses are the same.

## PolyBLEP

Replace each discontinuity with a 2-sample polynomial residual. With phase `t ∈ [0, 1)` and increment
`dt = f0/fs` (< 0.5):

```
t < dt       : u = t/dt,        blep = 2u − u² − 1   (= −(1−u)²)
t > 1 − dt   : u = (t − 1)/dt,  blep = u² + 2u + 1   (= (1+u)²)
otherwise    : 0
```

```cpp
inline double polyBlep(double t, double dt) noexcept {
    if (t < dt)       { const double u = t / dt;         return u + u - u * u - 1.0; }
    if (t > 1.0 - dt) { const double u = (t - 1.0) / dt; return u * u + u + u + 1.0; }
    return 0.0;
}
double saw   = (2.0 * phase - 1.0) - polyBlep(phase, dt);
// pulse width pw ∈ [0.05, 0.95]: rising edge at 0, falling edge at pw
double pulse = (phase < pw ? 1.0 : -1.0)
             + polyBlep(phase, dt)
             - polyBlep(std::fmod(phase - pw + 1.0, 1.0), dt);   // NOT (phase + pw)
```

Check: the naive saw jumps by −2 at the wrap; subtracting the residual brings both sides to 0, making the waveform
continuous across the wrap. Measured with the harness (48 kHz, saw): about 17 dB less aliasing than naive below
15 kHz, but only ~9 dB at the worst spur just under Nyquist, and at C8 (4186 Hz) the worst alias below 15 kHz is
still ~−35 dB relative to the fundamental. Cheap and a large improvement — but not "alias-free".

Triangle: integrate a PolyBLEP square with a leaky integrator and normalise its amplitude, or apply PolyBLAMP
(the integrated residual) at the two corners.

Phase: keep the accumulator in double; compute `dt` from the *smoothed* frequency each sample (glide, pitch bend,
FM); clamp `dt < 0.5`.

## When PolyBLEP isn't enough

- **Hard sync, very clean top octaves**: MinBLEP (precomputed minimum-phase windowed-sinc step residuals inserted at
  the exact sub-sample discontinuity time).
- **Arbitrary waveforms**: mipmapped wavetables. One table per octave (or half-octave) built by inverse FFT keeping only
  harmonics with `k·f_max < fs/2` for that table's highest playable pitch; crossfade between adjacent tables as pitch
  moves; rebuild (off-thread) when fs changes.
- **Physical-modelling waveguides** (strings, piano): (1) the total loop delay must equal `fs/f0` samples, so the
  dispersion allpass cascade's delay must stay well below that — a fixed 8-stage dispersion filter can add > 30
  samples and drag C8 more than two octaves flat at 48 kHz; budget it per note. (2) Express modulation depths,
  pluck/excitation shapes and decay poles in seconds/Hz, not sample counts, so the instrument sounds the same at every
  rate.

## Voices

- Voice state in structure-of-arrays layout if you vectorise across voices (`performance-and-shipping.md`).
- Voice stealing, release tails and note-off handling are timing contracts: see `timing-midi-state.md`.

## Verification

An oscillator's own harmonics are legitimate, so the single-tone method needs one change: render a sustained note at
a high fundamental (e.g. MIDI 96/108 = 2093/4186 Hz, no envelope or filter) and run
`dsp_harness.py measure alias out.wav --f0 F --harmonics-ok [--max-freq 15000]`. In-band harmonics k·F are excluded
and every other peak is reported as an alias, labelled with the harmonic that folded there.

Pick a pitch that doesn't divide fs neatly — 2000 Hz at 48 kHz folds every alias exactly onto a harmonic, hiding it
(the harness rejects that as an invalid stimulus). Render the naive version too: the band-limited one must be clearly
better, and must meet whatever threshold the spec sets for the top of the playable range. Typical numbers are in
`verification.md`.
