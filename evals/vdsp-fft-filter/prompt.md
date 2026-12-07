---
tags: [skill-creator]
max_turns: 40
timeout_seconds: 1200
allowed_tools: [Read, Glob, Grep, Skill, Write, Edit, Bash]
---

FFTFilter.swift is our linear-phase low cut (runs in an AVAudioSourceNode render block). three complaints: it's louder than bypass, low-cut mode sounds gritty/smeared on sustained notes, and even flat mode doesn't null against the dry signal when we line it up with the 1023-sample latency. please find and fix the problems and explain them in FIX.md

Input files: FFTFilter.swift
