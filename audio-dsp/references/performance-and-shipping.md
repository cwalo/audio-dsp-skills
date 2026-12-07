# Performance, validation, portability and repo workflow

## Tail latency, not average CPU

Passing RealtimeSanitizer is necessary, not sufficient: the *worst* callback must fit the budget. A processor that
averages 0.25 ms but spikes to 1.65 ms every 32nd callback (unpartitioned FFT, cache-thrashing preset swap, denormal
traps) drops out at 64 frames / 48 kHz even though "CPU is 19 %".

Benchmark by timing each `process()` call over a long render (thousands of calls, realistic block size, warm caches
and cold starts both) and report **median, p99, p99.9, max**, and the count of calls over budget. Reasonable target:
p99.9 and max under ~20 % of `B/fs` at B = 64, for 48 and 96 kHz. Also time silence vs. noise (silence/noise CPU ratio
< 1.2 rules out denormal traps).

## SIMD

- Independent per-sample loops (`out[i] = in[i]·gain`) auto-vectorise; recursive filters (`y[n]` depends on `y[n−1]`)
  don't vectorise across time.
- Vectorise *across channels or voices* instead, using Structure-of-Arrays: store `phase[8]`, `cutoff[8]`, `s1[8]` … so
  one SIMD register advances 4–8 voices at once. Array-of-Structures (`Voice{phase, cutoff, s1}`[8]) defeats this.
- Use the platform's vector library for bulk operations (Accelerate/vDSP on Apple, IPP on Intel) and the language's
  SIMD types for SoA voice math (`languages/` lists them).
- SIMD tail loops can change floating-point summation order between block sizes. If block-size invariance fails at the
  1e-6 level only on long resonant feedback chains, either enforce a fixed reduction order or document a relaxed
  1e-5 tolerance in the spec — don't just loosen the test.

## Cheap wins (only after profiling)

- Hoist transcendentals: `exp(−1/(τ·fs))` ballistics, constant pan laws (`sin`/`cos`), DC-blocker poles — compute when
  parameters or fs change, not per sample. (A per-sample `tan` for a *modulated* cutoff is legitimate.)
- Replace repeated trigonometric windows (e.g. per-grain Blackman–Harris) with precomputed tables.
- Gate UI-only analysis (spectrum filter banks, scopes) off when the editor is closed.
- Keep I/O buffers in float (half the cache footprint) and sensitive states (filter integrators, accumulators, phase)
  in double.

Loop: **measure → change one bottleneck → re-run the full correctness suite → re-benchmark.** An optimisation that
changes the measurements is a bug until shown otherwise.

## Validation gauntlet (plugins)

1. `pluginval --strictness-level 10 --rtcheck enabled` (random block sizes, parameter fuzzing, state round-trip,
   threading, real-time allocation checks).
2. `auval -v <type> <subtype> <manufacturer>` for Audio Units (Logic refuses failures).
3. `clap-validator validate …` and Steinberg's VST3 `validator`.
4. Headless DSP tests under ASan, UBSan, TSan and RTSan.

If a tool isn't installed, report `SKIPPED (tool unavailable)` — never `PASS`.

## macOS portability

The three bugs that make a plugin work locally and fail on someone else's Mac:
- **Deployment target**: pin `CMAKE_OSX_DEPLOYMENT_TARGET` / `MACOSX_DEPLOYMENT_TARGET` explicitly so older systems
  don't crash on missing symbols.
- **Universal binary**: build `arm64;x86_64` so Apple Silicon and Intel/Rosetta hosts both load it.
- **Signing and notarisation**: Developer ID signature, Hardened Runtime, `xcrun notarytool`, verify with
  `codesign --verify --deep --strict` — otherwise Gatekeeper quarantines it as "damaged".

## Repository layout that keeps DSP auditable

```
dsp-spec.md          # human-owned: topology, headroom, latency, tolerances
dsp_core/            # small, dependency-free DSP primitives (<~100 lines each, equations in comments)
  processor_chain    #   mirrors dsp-spec.md one-to-one
tests/               # measurement harness: agent may run it and add stricter tests, never weaken it
plugin_shell/        # host wrapper, UI, presets, build/CI — boilerplate the agent can move fast in
```

The core has no framework, OS or UI imports, so it can be rendered offline and measured. In an app (rather than a
plugin), the same split applies: a pure DSP module that the render block calls, and everything else outside it.

## Rules for the agent (anti-sycophancy)

1. **Spec before code** — no DSP edits until the contract/spec is agreed.
2. **No self-authored easy tests** — add stricter tests if you like; never relax thresholds or replace adversarial
   stimuli with gentle synthetic clips.
3. **No corpus rationalisation** — a failing test isn't "subtle" or "musical". Find the root cause in the core and fix
   the math.
4. **Honesty over green checkmarks** — unavailable tools are `SKIPPED`, unrun tests are unrun, and numbers are printed.
