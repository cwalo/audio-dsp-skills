# Real-time constraints, signal flow, headroom and bypass

This file states the rules in language-neutral terms. `languages/` maps them to specific languages (where
allocation, locks and dispatch hide; atomics; denormal control; tooling). If a render-thread skill for your engine
or project is installed, it is the authority on plumbing; this file covers what the DSP inside it must respect.

## The budget

`T_budget = B / fs` — and it is shared with the driver, the host's mixer, every other plugin and scheduling jitter.

| B \ fs | 44.1 kHz | 48 kHz | 96 kHz | 192 kHz |
|---|---|---|---|---|
| 32 | 0.73 ms | 0.67 ms | 0.33 ms | 0.17 ms |
| 64 | 1.45 ms | 1.33 ms | 0.67 ms | 0.33 ms |
| 256 | 5.8 ms | 5.3 ms | 2.7 ms | 1.3 ms |

One callback over budget is an audible dropout, so the worst case matters, not the average.

## Forbidden on the audio thread

| Problem | Why it breaks real time | Typical sources (see `languages/` for each language's list) |
|---|---|---|
| Heap allocation | the allocator can lock, page-fault or call the kernel: unbounded time | growing arrays/strings, creating objects, closures that capture, boxing values |
| Deallocation | same as allocation; often triggered implicitly | dropping/releasing the last reference to an object, replacing a field that owns memory |
| Locks | priority inversion: a low-priority thread holding the lock stalls audio | mutexes, `sync` dispatch, actors/`await`, logging libraries, framework helpers that lock internally |
| System calls, I/O, logging | unbounded latency | printing, logging, file or network access |
| Exceptions, panics | unwinding allocates and takes runtime locks; a panic may abort the host | throwing calls, bounds-checked indexing, unwrapping, checked integer overflow |
| Expensive dynamic dispatch | some runtimes dispatch through locks or caches | Objective-C messaging, reflection; plain virtual/vtable calls are fine |
| Garbage collection | a collection pause can land in a callback | any allocation at all in GC'd languages |
| Unbounded or bursty work | the worst callback blows the budget | spinning on external state, one large FFT every N callbacks |
| Subnormal floats | IIR/reverb tails decaying below ~1.18e-38 can take 10–100× CPU on silence (worst on x86) | feedback paths without flushing |

Framework helpers deserve suspicion: several popular ones take locks or allocate internally (for example JUCE's
MIDI keyboard-state and message-collector helpers). `languages/` lists the known ones.

## The control ↔ audio boundary

- **Preallocate in `prepare(sampleRate, maxBlock)`**: delay lines (sized for 192 kHz), oversampling scratch, FFT
  workspaces, voice pools. Audio-thread code only reads and writes that memory.
- **Scalar parameters**: lock-free atomics with relaxed ordering (a float stored directly if the language has a
  lock-free atomic float, otherwise as its 32-bit pattern). Verify lock-freedom where the language lets you.
- **Heavy swaps** (new IR, wavetable set, preset graph): build off-thread, publish the pointer with a release store,
  read with an acquire load, and free the retired object off-thread only after the audio thread acknowledges it is no
  longer in use. Never free on the audio thread.
- **Meters and scopes**: peak/RMS via an atomic (atomic max, or swap-to-zero on the UI timer); waveforms/spectra via a
  fixed-size SPSC ring or triple buffer. If the UI lags and the ring is full, drop the visual frame — never block audio.
- **Denormals**: enable flush-to-zero at callback entry where the language allows it (MXCSR FTZ/DAZ on x86, FPCR.FZ on
  ARM) *and* flush feedback states portably (`if (abs(x) < 1e-24) x = 0`) so offline tests and other hosts behave
  the same.

## Let a tool answer "is this real-time safe?"

Asking an agent will get "yes". Check mechanically, with whatever the language offers:
- **Sanitizers that trap real-time violations**: Clang's RealtimeSanitizer (`-fsanitize=realtime` with
  `[[clang::nonblocking]]`) for C/C++; allocation-asserting allocators (e.g. Rust's `assert_no_alloc`); compiler
  performance annotations (Swift's experimental `@_noLocks`/`@_noAllocation`). Details per language in `languages/`.
- **An allocation counter** around the process call in the offline test (interpose the allocator) when no sanitizer
  exists — with a deliberate allocation as a positive control, so a zero count means something.
- **Plugin validators** with real-time checks: `pluginval --rtcheck enabled`.

## Signal flow and gain staging

Block order often matters more than the math inside each block. Reverb→distortion and distortion→reverb are
different effects; a soft clipper *before* a compressor crushes the peaks the detector should see, breaks every ratio
and caps the output. Defending such a ceiling with an unrelated rule of thumb (e.g. a streaming −1 dBTP delivery
target) is "corpus rationalisation" — a plausible training-data fact used to excuse a topology bug.

Four rules:
1. **Float headroom is free.** A clean processor passes ≥ +24 dBFS without unrequested clipping. No arbitrary
   ceilings.
2. **Unity at neutral.** Drive/compression/EQ at neutral → output equals input in level, phase and latency.
3. **Sample-exact parallel latency (PDC).** If the wet path has D_wet samples of latency (oversampling filters,
   lookahead, FFT framing), delay the dry path by D_wet before mixing, and report D_wet to the host. For non-integer
   latency (e.g. ADAA's half sample) either align with a fractional allpass or document the comb trade-off.
4. **Spec before code.** Lock block order, nominal headroom per stage, oversampling factor, total latency and dry/wet
   law in writing first.

## Click-free, latency-preserving bypass

`if (bypassed) return;` is wrong twice: switching from wet to dry is a step discontinuity (click), and if the wet path
has latency, bypass also shifts the track in time.

Keep the dry delay line running all the time and crossfade over 5–10 ms with a smoothed bypass gain b ∈ [0, 1]:

`y[n] = b[n] · x[n − D_wet] + (1 − b[n]) · y_wet[n]`

Reported latency stays D_wet in both states. Dry/wet mix uses the same aligned dry signal: `y = (1−m)·x_dry + m·y_wet`
with m smoothed (use an equal-power law only if the spec says the paths are uncorrelated).

## Host-facing edge cases that are really signal-flow bugs

- 0-sample or 0-channel blocks: return before touching channel pointers.
- Blocks larger than the promised maximum (whatever the format calls it): sub-block internally; never
  reallocate or silently skip processing.
- Mono-out layouts: downmix as `0.5·(L+R)`, not "drop R" or `outR = outL` aliasing.
- Mono-in/stereo-out and sidechain layouts: test them explicitly.
