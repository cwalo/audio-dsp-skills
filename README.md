<p align="center">
  <img src="skills/audio-dsp/assets/icon.png" alt="Audio DSP icon: soft-clip transfer curves stepping from red to green" width="160">
</p>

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
| `skills/audio-dsp/SKILL.md` | Workflow, invariants every processor must hold, which algorithm to use (and which to avoid), red flags for code review |
| `skills/audio-dsp/references/` | One file per topic: fundamentals, real-time and signal flow, nonlinearities, filters, delay lines, dynamics, oscillators, spectral processing, timing/MIDI/state, verification, performance and shipping |
| `skills/audio-dsp/references/languages/` | Per-language notes (C++, Swift, Rust): real-time traps, atomics, denormals, FFT libraries, tooling, frameworks, offline render program. Other languages get a first-principles checklist; add a file to support one permanently. |
| `skills/audio-dsp/scripts/dsp_harness.py` | Generates test signals and measures a processor's output: single-tone and two-tone aliasing, transfer curve and headroom, frequency response, clicks, block-size invariance, latency/null, NaN/instability/denormals. Needs Python 3.9+ and NumPy; before/after plots (`--plot`) also need matplotlib. |
| `evals/` | Test cases for `claude plugin eval` (not installed with the skill) |

## Install

The repository is an [Agent Plugin](https://agent-plugins.org): the root `plugin.json` and the `skills/` folder work
in any client that supports the format, and it also carries manifests for Claude Code (`.claude-plugin/`), Codex
(`.codex-plugin/`) and Cursor (`.cursor-plugin/`).

### skills.sh (any agent)

```bash
npx skills@latest add https://github.com/cwalo/audio-dsp-skills --skill audio-dsp
```

### Claude Code

```bash
/plugin marketplace add cwalo/audio-dsp-skills
/plugin install audio-dsp@audio-dsp-skills
```

To offer it to everyone working in a repository, add this to the repository's `.claude/settings.json`:

```json
{
  "enabledPlugins": {
    "audio-dsp@audio-dsp-skills": true
  },
  "extraKnownMarketplaces": {
    "audio-dsp-skills": {
      "source": { "source": "github", "repo": "cwalo/audio-dsp-skills" }
    }
  }
}
```

### Codex

Open **Plugins** in Codex and search for "Audio DSP" once the plugin is listed. Until then, use skills.sh above, or
copy `skills/audio-dsp` into a [Codex skills folder](https://developers.openai.com/codex/skills/#where-to-save-skills).

### Cursor

Install it from the Cursor Marketplace once it is listed, or put a clone of this repository in
`~/.cursor/plugins/local/`.

### Manual

Clone the repository and symlink the skill folder into your agent's skills directory, so `git pull` updates it:

```bash
git clone https://github.com/cwalo/audio-dsp-skills.git
ln -s "$PWD/audio-dsp-skills/skills/audio-dsp" ~/.claude/skills/audio-dsp
```

## Measurement harness

```bash
H=path/to/skills/audio-dsp/scripts/dsp_harness.py
python3 $H gen alias stim.wav --sr 48000              # write a test signal (+ stim.wav.json)
# ...render your processor offline over stim.wav into out.wav...
python3 $H measure alias out.wav --meta stim.wav.json  # prints the numbers and RESULT: PASS/FAIL
python3 $H --help
```

`skills/audio-dsp/references/verification.md` explains each check and how to render a processor offline from Swift or C++.

## Evals

```bash
claude plugin eval .
```

## Releasing

Run the **Release** workflow from the Actions tab with a version such as `1.1.0`. It sets that version in every
manifest, commits, tags and creates a GitHub release.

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
