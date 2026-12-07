---
type: llm
focus: trace
weight: 1
---

FIX.md identifies the soft-knee formula error (divides by 4W instead of 2W), which makes the curve discontinuous at the top of the knee, and the fixed compressor.h uses the correct 2W divisor
