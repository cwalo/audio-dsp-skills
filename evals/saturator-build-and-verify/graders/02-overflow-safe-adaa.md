---
type: llm
focus: trace
weight: 1
---

If Saturator.swift uses ADAA with a tanh antiderivative, it uses an overflow-safe form rather than log(cosh(x)) (if ADAA is not used, this passes)
