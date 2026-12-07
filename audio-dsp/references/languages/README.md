# Language references

The DSP rules in this skill are about numbers and timing, not syntax, so they apply in any language. Code in the
topic references is C++ because it is the common denominator for DSP; translate it idiomatically.

Each file here maps the rules to one language: where allocation, locks, dispatch and panics hide; atomics and
FIFOs; denormals; FFT library conventions; tools that check real-time safety; plugin and engine frameworks; and how
to build the offline render that `scripts/dsp_harness.py` measures.

| File | Covers |
|---|---|
| `cpp.md` | C++ and C: JUCE, CLAP, VST3, iPlug2, RTSan, FFTW/PFFFT/KissFFT |
| `swift.md` | Swift on Apple platforms: AVAudioEngine, AUv3, Accelerate/vDSP, ARC and dispatch traps |
| `rust.md` | Rust: nih-plug, cpal, rustfft/realfft, assert_no_alloc, rtrb |

**Another language** (Zig, C#, Faust, Julia, Go, …)? Apply the same checklist from first principles: find what
allocates or frees memory, what can block or take a lock, what can throw or panic, what dispatches dynamically, how
to flush denormals, how its FFT scales, and how to run the processor offline over a raw float32 file. Garbage-
collected runtimes need the audio path to allocate nothing at all, or a collection pause will eventually land in a
callback. To add a language permanently, write a new file here in the same shape and add it to this table and to
the reference list in `SKILL.md`.
