---
type: llm
focus: trace
weight: 1
---

FIX.md identifies the vDSP real-FFT scaling convention (forward result is 2x the DFT / round trip is 2N) as the cause of the output being too loud, and the fixed code scales correctly (flat mode at unity gain)
