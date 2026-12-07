---
name: audio-dsp
description: Engineering rules, reference math and a measurement harness for audio DSP code — filters and EQ, compressors/limiters, saturation and distortion, oscillators and synth voices, delays/chorus/flanger, reverb and convolution, FFT/STFT spectral work, oversampling and resampling, parameter smoothing, tempo sync and MIDI timing, and plugin or engine code in any language (C++/JUCE/CLAP/VST3, Rust/nih-plug, Swift/AVAudioEngine/AUv3, Accelerate/vDSP, …). Use it whenever you write, change, debug or review code that computes audio samples or designs a signal chain, and whenever the symptom is aliasing or harshness, clicks, zipper noise, pops on bypass, NaN or sudden silence, CPU spikes on silence, comb filtering, level or latency mismatch, or behaviour that changes with buffer size or sample rate — even if nobody says "DSP". If a render-thread skill for your engine is installed, use both.
---

# Audio DSP

Condensed from *DSP for Vibecoders* (github.com/georgi/dsp-for-vibecoders), adapted to be language-neutral (C++, Swift,
Rust, …).

Agent-written DSP fails in a specific way: it compiles, the knobs respond, it sounds plausible on one loop — and it
aliases, clicks on automation, NaNs on a loud transient, clips where the spec never asked, or changes output when the
host's buffer size changes. Nobody notices until a user's session breaks. The defence is (1) a written contract before
code, (2) primitives that are known to be correct, and (3) black-box measurements you cannot talk your way past. This
skill gives you all three.

## Workflow

1. **Write the contract first.** Before touching sample code, state: inputs/outputs and channel layout, persistent
   state, every sample-rate dependency, latency (and whether it is reported to the host), block order of the signal
   chain, headroom per stage, the dry/wet law, bypass behaviour, and the invariants the block must satisfy (linear?
   time-invariant? unity at neutral? deterministic?). If the project has a spec (`dsp-spec.md`, a design doc, a plan),
   follow it; if your change would contradict it, stop and say so rather than quietly redesigning. If you can't state
   the contract, you can't audit the code — and neither can the reviewer.
2. **Set the budget before the quality.** Quality costs latency and CPU, and those belong to the user's product,
   not to you. Use the latency/CPU budget and quality target from the spec or the user; if there is none, pick an
   economical default (see *Quality is a trade-off*) rather than the best measurement you can reach.
3. **Choose proven primitives** (table below) instead of inventing structures.
4. **Implement as a host-independent core**: `prepare(sampleRate, maxBlock)`, `reset()`, `setParameters(...)`,
   `process(...)`, `latencySamples()`. Allocate and compute rate-dependent coefficients in `prepare`; the per-sample
   path only reads and writes preallocated memory. Keep the math free of framework/UI types so it can be tested
   offline.
5. **Measure, don't assert.** Render the processor offline over adversarial stimuli and measure the output with
   `scripts/dsp_harness.py` (see *Verification*). Print the numbers.
6. **Report briefly and honestly** (see *Reporting*). Give the measured values next to each verdict. A test you could
   not run is `SKIPPED (reason)`, never `PASS`. A failing measurement is a bug in the math until proven otherwise —
   not "subtle", not "musical".

## Quality is a trade-off

Correctness is not negotiable: no NaN, no clicks, no block-size dependence, sample-exact alignment, the spec's
curve. *Quality* — how far below the noise aliasing sits, how flat a fractional delay is above 15 kHz — is bought
with latency and CPU, and the right price depends on the product (a tracking plugin and a mastering offline render
want different answers).

- **Default to the economical design** when nobody has set a budget: e.g. 2× oversampling + ADAA1 for saturation,
  cubic Hermite for modulated delays, minimum-phase IIR half-bands for low latency. Keep added latency around 1 ms or
  less and CPU in the same order as similar effects.
- **Make expensive quality a setting, not the default.** If more is reachable (4–16× oversampling, linear-phase
  filters, longer kernels), expose it as a quality option (e.g. `standard`/`high`, chosen in `prepare` because it
  changes latency) and report latency and CPU per option.
- **Don't escalate silently.** If meeting a target needs a big jump in latency or CPU, stop at the economical design
  and give the user the options with numbers — e.g. "2×: worst alias −38 dBFS, 64 samples, 0.4 % CPU; 8×: −75 dBFS,
  119 samples, 1.2 % CPU" — and let them choose.
- The −70 dBFS aliasing gate below is the target for a high-quality mode; for the default mode, measure, report the
  figure, and state the trade-off.

## Invariants that hold for every processor

- **Nothing hardcodes a sample rate or block size.** Times, cutoffs, decays, LFO rates, delay lengths and modulation
  depths are in seconds/Hz and converted with the current `fs`. A literal `44100`, `48000`, `512` or a raw per-sample
  decay like `0.996` in DSP code is a bug.
- **Float has headroom; use it.** A clean stage passes at least +24 dBFS without clipping. No arbitrary output
  ceilings unless the spec asks for a limiter or clipper.
- **Neutral settings are transparent**: output equals input in level, phase and latency.
- **Parallel paths are sample-aligned.** If the wet path has latency D (oversampling, lookahead, FFT), delay the dry
  path by exactly D and report D to the host. A one-sample mismatch in a 50/50 mix is already −6 dB at fs/3.
- **Every continuous parameter is smoothed per sample** (one-pole, `α = exp(−1/(τ·fs))`, τ ≈ 5–20 ms). Smooth
  cutoff in log/octave space and gain reduction in dB.
- **Every nonlinearity has an anti-aliasing plan** (oversampling, ADAA, or both), an overflow-proof formulation, and a
  DC blocker if it is asymmetric.
- **Never drop, duplicate or skip samples** to manage delay bounds, alignment or CPU. A dropped sample is a click with
  broadband aliasing.
- **Output is independent of block size**: one 4096-frame block and random prime-sized chunks must give the same
  samples (≤ 1e-6). Split blocks at event timestamps; never apply parameter or MIDI changes at block start "for now".
- **No NaN/Inf ever escapes**, and silence doesn't send the CPU into denormal handling. Flush tiny values in
  feedback states.
- **Comments are not evidence.** `// PolyBLEP saw` over `2*phase - 1` is a defect, not a feature. Verify behaviour by
  measuring.

## Choosing primitives

| Need | Use | Avoid (and why) |
|---|---|---|
| Modulated / automated filter | TPT/ZDF state-variable filter (Simper/Zavalishin), double-precision state | Direct Form I/II biquads under modulation — states hold energy scaled by old coefficients, so they click or blow up |
| Static EQ band, rarely moved | RBJ biquad in Transposed Direct Form II | Direct Form I with float state at low cutoffs |
| Saturation / clipping | Normalised `tanh(g·x)/tanh(g)` with 2–8× oversampling, or 2× + ADAA1 | Bare `tanh(x)` at base rate (aliases); `log(cosh(x))` (overflows to NaN); Padé fast-tanh unclamped or clamped beyond ±3 |
| Fractional / modulated delay | Cubic Hermite on a power-of-two ring, causal base delay ≥ swing + 2 | Integer cast (zipper), linear (−3 dB dull at fs/4), clamping delay to 0, signed `%` wrap |
| Compressor / limiter | Linked detector, dB-domain ballistics, quadratic soft knee, true lookahead with O(1) sliding max | Clipper before the detector; unlinked stereo by default; O(N) per-sample peak scans |
| Classic oscillator | PolyBLEP saw/pulse; MinBLEP or mipmapped wavetables for hard sync / clean top end | Naive `2*phase-1` saw or sign() square |
| Long convolution | Non-uniform partitioned convolution | One big FFT per N callbacks (burst latency blows the deadline) |
| Spectral processing | STFT with internal ring buffers, COLA-valid window/hop, identity null test first | Framing tied to host block size; Hann·Hann at 50% overlap |
| Parameter changes | Per-sample one-pole smoothing; sub-block split at event offsets | Per-block steps (zipper noise, block-size dependence) |

## Real-time constraints (the DSP side)

The callback budget is `B / fs` for the entire host — 1.33 ms at 64 frames / 48 kHz, 0.33 ms at 192 kHz. What matters
is the worst callback, not the average. On the audio thread: no allocation (including hidden ones — growing
arrays/strings, closures that capture, dropping the last reference to a heap object), no locks, no I/O or logging, no
exceptions, no unbounded loops, no periodic giant bursts. Preallocate everything for the highest sample rate you
support (192 kHz) in `prepare`. Swap heavy objects (impulse responses, wavetables) by building them off-thread,
publishing with release/acquire, and reclaiming the old one off-thread.

Details: `references/realtime-and-topology.md`. Where these hide in your language (and which tools catch them):
`references/languages/`. If an engine- or project-specific render-thread skill is installed, it is the authority on
plumbing (render blocks, buffer lists, threading); this skill covers what the math does inside it.

## Verification

Rule zero: you may add stricter tests, but never weaken a threshold, swap an adversarial stimulus for an easy one,
or generate your own gentle test audio to get a pass. If a test fails, fix the math in the core.

`scripts/dsp_harness.py` (needs only Python 3 + numpy) generates the stimuli and measures the processor's output.
Render the processor offline (a tiny CLI or unit test that reads the stimulus, processes it, writes a WAV or raw
`.f32`) and run:

```bash
H=<this skill's directory>/scripts/dsp_harness.py   # the folder that holds this SKILL.md
python3 $H gen alias stim.wav --sr 48000         # single tone > fs/4: every spur below Nyquist is aliasing
python3 $H measure alias out.wav --meta stim.wav.json
python3 $H measure alias osc.wav --f0 2093 --harmonics-ok --max-freq 15000   # oscillators: own harmonics allowed
python3 $H gen steps steps.wav                   # 1 kHz steps, -60 → +18 dBFS: transfer curve + headroom
python3 $H measure steps out.wav --meta steps.wav.json --expect unity        # clean stage / neutral settings
python3 $H measure steps out.wav --meta steps.wav.json --expect compressor --threshold -18 --ratio 4 --knee 6
python3 $H gen broadband bb.wav; python3 $H gen blocks --frames 240000 --seed 1   # prime block schedule
python3 $H measure blocksize out_one_block.wav out_chunked.wav
python3 $H gen sine s.wav --seconds 10           # sweep every parameter while processing this
python3 $H measure clicks out.wav
python3 $H gen chaos c.wav                       # 0 dBFS impulse + silence
python3 $H measure chaos out.wav
python3 $H measure null bb.wav out.wav --expect-lag 64    # neutral/bypass transparency + reported latency
python3 $H gen imd imd.wav; python3 $H measure imd out.wav --meta imd.wav.json   # IMD vs alias split
python3 $H gen noise n.wav                       # low-level white noise for frequency response
python3 $H measure response n.wav before.wav after.wav --labels before,after --flat 0.5 --plot response.png
python3 $H --help                                # all options
```

Default gates (override only with a reason written down):

| Gate | Threshold | Catches |
|---|---|---|
| Block-size invariance | peak residual ≤ −120 dBFS (1e-6) | per-block smoothing, LFO drift, framing bugs |
| Single-tone aliasing | spurs ≤ −70 dBFS in a high-quality mode; measured and reported for the default mode | missing oversampling, broken ADAA |
| Transfer curve | within ±0.2 dB of spec, −60…+18 dBFS | wrong stage order, hidden ceilings |
| Clicks under parameter sweeps | no impulsive HF spikes | missing smoothing, dropped samples, wrap bugs |
| Chaos (impulse + silence) | 0 NaN/Inf, bounded and decaying tail | unstable poles, denormals |
| Null at neutral / bypass | ≤ −120 dBFS at the reported latency | latency misreport, non-transparent "neutral" |

Things that make a measurement lie (the harness catches some, not all): test tones that divide fs neatly (aliases
hide under harmonics), a pure sine for null/latency tests (periodic, so the lag is ambiguous — use the broadband
stimulus), and a compressor's static curve measured with slow attack (ballistics shift the steady-state level —
measure the curve at minimum attack and test timing separately). `references/verification.md` explains each check,
how to build the offline render (programs for C++, Swift and Rust in `references/languages/`), and calibration numbers measured on reference processors.

Also run with at least 44.1, 48, 96 and 192 kHz, and across a live sample-rate change. Numbers verify the
technical contract; they don't verify that it sounds good — say so, and leave the listening to the human
(`references/verification.md` has the listening protocol).

## Reporting

The reader wants to know what was wrong, what changed, whether it worked and what they must decide — in that
order, on one screen. Long write-ups get skimmed or skipped.

- **Final message and write-up (FIX.md / NOTES.md): about a screen.** One line per problem (symptom → cause →
  fix), one before/after table with the 3–6 numbers that matter, decisions the user must make (with the trade-off
  in numbers), and what was not tested. Method details, every intermediate number and ablations go in a test log,
  not the summary.
- **Show it, don't describe it.** When a curve tells the story, add `--plot` (frequency response with
  `measure response`, transfer curve with `measure steps`, spectrum with `measure alias`) and pass the original
  render with `--overlay` (or as an extra file to `response`) so before and after sit on one figure. One to three
  figures, referenced from the write-up. Every figure needs labels a reader understands without the test code
  ("original", "fixed @128"), not file names or "#1", and a one-line caption in the write-up saying what it shows and
  what to look for. If two curves coincide — often the very evidence that the fix worked — say so in the legend or
  caption ("fixed @128 and @1024 are identical"); a line silently hidden under another reads as missing data.
- **Code comments stand on their own.** Explain why the code is the way it is in the comment itself. Don't point at
  FIX.md, test logs, review notes or anything else that lives outside the codebase or won't be committed — those
  files disappear and the comment rots.
- **Keep the deliverables findable.** Put test programs and scripts in a `tests/` folder, delete rendered audio,
  stimuli and build products when done (leave a script that regenerates them), and keep a copy of the original
  file only inside `tests/` so the changed file itself is the obvious deliverable.

## Red flags in a diff

- Allocation, locks, logging, `setValueNotifyingHost`, string-keyed parameter lookups, or framework MIDI helpers that
  take locks, reachable from the process callback.
- Base-rate `tanh`/`atan`/hard clip; `log(cosh(x))`; Padé tanh clamped past ±3; asymmetric curve with no DC blocker.
- Direct Form biquads whose coefficients change per sample or per block under LFO/envelope.
- `delayIdx % size` on signed ints; `(int)delaySamples`; `if (delay < 2) skip`; O(N) peak scans per sample.
- Hardcoded rates/sizes or raw per-sample decays; modulation depths in samples.
- `if (bypassed) return;` — instant, un-crossfaded bypass that also drops the latency.
- A spec that says one block order and code that does another (e.g. clipper ahead of a compressor's detector).
- Missing guards for 0-sample/0-channel blocks; blocks larger than the promised maximum not sub-blocked.
- MIDI events at offsets ≥ block length silently dropped; All-Notes-Off implemented as a hard `reset()`.
- Renamed parameter IDs or state keys (breaks every saved project).
- Any phrase like "this deviation is subtle and musically acceptable" closing a failed measurement.

## Languages

The rules are about numbers and timing, so they hold in any language. Code snippets in the references are C++, the
common denominator for DSP; translate them idiomatically rather than literally. Before writing or reviewing code,
read the file for the language in use — `references/languages/cpp.md`, `swift.md` or `rust.md` — for where
allocation, locks, dispatch and panics hide, atomics and denormal control, FFT conventions, tooling and the offline
render program. For any other language, `references/languages/README.md` gives the checklist to apply from first
principles.

## Reference files

Read the one(s) that match the task; each is self-contained.

| File | Read when |
|---|---|
| `references/fundamentals.md` | sampling, Nyquist/fold-back math, dB vs dBFS/dBTP/LUFS, comb filtering from latency, LTI limits |
| `references/realtime-and-topology.md` | callback budget, forbidden operations, control↔audio boundary, denormals, sanitizers, gain staging, PDC, bypass |
| `references/nonlinear.md` | saturation, clipping, waveshaping, oversampling choices, ADAA, normalisation, DC blocking |
| `references/filters.md` | any filter, especially modulated; ZDF-SVF code; parameter smoothing |
| `references/delay-lines.md` | delays, chorus/flanger/vibrato, tape wow, fractional interpolation, ring-buffer indexing |
| `references/dynamics.md` | compressors, limiters, gates, envelope followers, knees, lookahead, stereo link, M/S |
| `references/oscillators.md` | oscillators, synth voices, PolyBLEP, wavetables, waveguides |
| `references/spectral.md` | FFT scaling (incl. vDSP), windows, STFT/COLA, convolution, partitioning |
| `references/timing-midi-state.md` | tempo sync, transport, sample-accurate events, MIDI voices, lifecycle/reset policy, host edge cases, parameter IDs and state |
| `references/verification.md` | writing tests or a harness, interpreting `dsp_harness.py`, thresholds, listening protocol |
| `references/performance-and-shipping.md` | profiling, tail latency, SIMD/SoA, hoisting transcendentals; validators, macOS portability, repo layout |
| `references/languages/cpp.md`, `swift.md`, `rust.md` | the language in use: real-time traps, atomics, denormals, FFT libraries, tooling, frameworks, offline render program |
| `references/languages/README.md` | any other language: the checklist to apply, and how to add a language file |
