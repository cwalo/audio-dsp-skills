# audio-dsp-skills

Agent skills for real-time audio processing.

## Skills

### `audio-dsp`

Engineering rules, reference math and a measurement harness for audio DSP code. It covers filters and EQ, dynamics,
saturation, oscillators, delays and modulation effects, convolution and FFT/STFT work, oversampling, parameter
smoothing, tempo sync and MIDI timing, and plugin or engine code (VST3, AU/AUv3, CLAP, JUCE, AVAudioEngine,
Accelerate/vDSP). The guidance is language-neutral; code examples are C++, with per-language notes for C++, Swift and Rust.

An agent using the skill follows four steps: write the processor's contract before writing code, use known-good
building blocks, render the processor offline and measure it, and report the measured numbers. The skill holds:

| Path | Contents |
|---|---|
| `audio-dsp/SKILL.md` | Workflow, invariants every processor must hold, which algorithm to use (and which to avoid), red flags for code review |
| `audio-dsp/references/` | One file per topic: fundamentals, real-time and signal flow, nonlinearities, filters, delay lines, dynamics, oscillators, spectral processing, timing/MIDI/state, verification, performance and shipping |
| `audio-dsp/references/languages/` | Per-language notes (C++, Swift, Rust): real-time traps, atomics, denormals, FFT libraries, tooling, frameworks, offline render program. Other languages get a first-principles checklist; add a file to support one permanently. |
| `audio-dsp/scripts/dsp_harness.py` | Generates test signals and measures a processor's output: single-tone and two-tone aliasing, transfer curve and headroom, frequency response, clicks, block-size invariance, latency/null, NaN/instability/denormals. Needs Python 3.9+ and NumPy; before/after plots (`--plot`) also need matplotlib. |
| `audio-dsp/evals/` | Test cases in the format `claude plugin eval` reads |

#### Install

Claude Code loads skills from `~/.claude/skills/`. Symlink the skill there so updates to this repo apply directly:

```bash
git clone git@github.com:cwalo/audio-dsp-skills.git
ln -s "$PWD/audio-dsp-skills/audio-dsp" ~/.claude/skills/audio-dsp
```

Or copy the `audio-dsp` folder into `~/.claude/skills/` (or a project's `.claude/skills/`).

#### Measurement harness

```bash
H=~/.claude/skills/audio-dsp/scripts/dsp_harness.py
python3 $H gen alias stim.wav --sr 48000              # write a test signal (+ stim.wav.json)
# ...render your processor offline over stim.wav into out.wav...
python3 $H measure alias out.wav --meta stim.wav.json  # prints the numbers and RESULT: PASS/FAIL
python3 $H --help
```

`audio-dsp/references/verification.md` explains each check and how to render a processor offline from Swift or C++.

## Credit

The `audio-dsp` skill is condensed and adapted from
[**DSP for Vibecoders**](https://github.com/georgi/dsp-for-vibecoders) by [georgi](https://github.com/georgi), an
engineering manual for building real-time audio software with coding agents. The skill's structure, rules and much
of its technical content come from that book. This repo reorganises it for agents, adds Swift and Apple-platform
notes and the measurement harness, and corrects a few claims that the harness measured differently (noted in the
reference files). Read the original for the full explanations, figures and worked examples.

## License

[MIT](LICENSE), for the material in this repository. *DSP for Vibecoders* is the work of its author and is not
covered by this license.
