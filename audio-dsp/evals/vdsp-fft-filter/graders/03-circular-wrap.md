---
type: llm
focus: trace
weight: 1
---

FIX.md identifies circular convolution wrap-around / truncated overlap because the FFT size (1024) is smaller than hop + taps - 1 (512 + 1023 - 1), and the fixed code uses a large enough FFT (or smaller hop / partitioning) with a correct overlap-add tail
