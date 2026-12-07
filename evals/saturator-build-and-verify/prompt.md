---
tags: [skill-creator]
max_turns: 40
timeout_seconds: 1200
allowed_tools: [Read, Glob, Grep, Skill, Write, Edit, Bash]
---

I need a tape-style saturation effect for my macOS app's audio engine. It's Swift and will be called from inside an AVAudioSourceNode render block. Controls: drive 1–8, mix 0–100%, output trim ±12 dB. Write it as a self-contained Saturator.swift I can drop in, and show me it isn't aliasing badly — we don't have any DSP test setup yet, so whatever you use to check it, leave it next to the file. Put everything in the current directory and finish with a short NOTES.md saying what you measured.
