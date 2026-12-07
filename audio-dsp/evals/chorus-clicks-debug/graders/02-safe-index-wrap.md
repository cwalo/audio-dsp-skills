---
type: llm
focus: trace
weight: 1
---

The fixed chorus.h no longer computes negative indices with signed modulo (uses a power-of-two mask with unsigned arithmetic, or adds the buffer size before wrapping)
