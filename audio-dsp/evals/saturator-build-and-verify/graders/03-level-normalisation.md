---
type: llm
focus: trace
weight: 1
---

Saturator.swift normalises level intentionally (e.g. tanh(g*x)/tanh(g), or an explicit compensation/trim) so loud signals are not attenuated by roughly 1/drive
