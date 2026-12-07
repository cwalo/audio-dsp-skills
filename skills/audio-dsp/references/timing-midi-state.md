# Musical time, automation, MIDI, lifecycle and state

A tremolo can pass every spectral check and still drift when the buffer size changes, jump phase at a loop point and
respond to automation one block late. Those are time bugs, not signal-math bugs.

## Four clocks

| Clock | Use for |
|---|---|
| Sample time `n/fs` | all DSP |
| Host transport (playhead, sample position, isPlaying, loop points) | where the song is |
| Musical time (bars, beats, PPQ) | tempo-synced LFOs, delays, arps, sequencers |
| Wall clock (`std::chrono`, `Date`, `CACurrentMediaTime`) | UI animation only — never DSP |

Samples per quarter note at constant tempo: `N_beat = 60·fs / BPM` (24 000 at 48 kHz / 120 BPM). With tempo ramps the
beat position is the integral of tempo: `beat(t) = beat(0) + ∫ BPM(τ)/60 dτ`.

Anchor tempo-synced phase to host PPQ while the transport runs (recompute phase from PPQ each block, don't
accumulate and drift); fall back to free-running sample-rate accumulation only when stopped, and blend rather than
jump when switching. Handle loop wrap-around and seeks explicitly.

## Sample-accurate event splitting

If a 256-frame block carries a cutoff change at offset 103 and a note-on at 188, applying both at offset 0 adds up to
a block of jitter and makes output depend on block size. Sort events by timestamp and process sub-blocks
[0, 103), [103, 188), [188, 256), applying each event at its boundary. Parameter smoothers then ramp from the exact
sample.

Drain all events: events timestamped ≥ the block length (some hosts send them) must be carried into the next block or
applied at the end, not silently dropped after the sample loop.

## MIDI voice contract (write it down)

- Pitch: `f(m) = 440·2^((m − 69)/12)` (plus pitch bend range and tuning if supported).
- Note-on with velocity 0 = note-off.
- Sustain pedal holds released notes until pedal-up; re-striking a held note — retrigger or new voice? Decide.
- Voice stealing priority (e.g. oldest releasing voice first, then oldest held). The stolen voice gets a short 3–8 ms
  fade-out in a parallel "steal tail" rather than being overwritten mid-cycle (click).
- Simultaneous note-on/off for the same key in one block: process in timestamp order; define ties.
- All-Notes-Off / All-Sound-Off / panic: release voices smoothly and keep effect tails unless the spec says hard
  silence. Don't implement it as `reset()` (instant zero = click).

## Lifecycle: separate policies, not one destructive `reset()`

| Event | Do | Don't |
|---|---|---|
| Sample-rate change | recompute every coefficient; resize buffers for the new rate off the audio thread; invalidate cached "already configured" flags | keep stale per-rate caches; reload factory preset 0 over user parameters inside `prepare` |
| Transport seek / loop | resnap tempo-synced phases; decide explicitly whether delay/reverb tails are cleared | silently keep or clear without a decision |
| Preset load | crossfade or smooth to new parameters; swap heavy resources off-thread | hard-switch state mid-note |
| `reset()` | zero all DSP state, snap smoothers to targets, re-seed PRNGs | leave filter/ADAA/oscillator history behind |

Determinism: offline bounces must be reproducible — seed PRNGs explicitly and re-seed on `reset()`, no dependence on UI
frame rate, wall-clock time or thread timing.

## Host edge cases

Real hosts will:
- Send 0-sample or 0-channel blocks (often just before a 17-sample one) — guard before touching channel pointers.
- Send blocks larger than the maximum promised in `prepare` — sub-block internally; never reallocate or skip
  processing.
- Request mono, mono→stereo, sidechain layouts, or render 100× faster than real time offline.
- Destroy and recreate the editor repeatedly while audio plays — async callbacks must not capture a raw `this`/`self`
  that may be gone (use a weak reference or the framework's safe pointer).

## Parameters and saved state

- **Parameter IDs are permanent public API.** Never rename them after release, even when refactoring variable names.
  Same for serialisation keys.
- **Versioned state**: store a `schemaVersion` in every state blob; migrate older versions deterministically; clamp
  out-of-range values on load.
- **Round-trip fuzz**: serialise random parameter states, restore into a fresh instance, require exact parameter
  recovery.
