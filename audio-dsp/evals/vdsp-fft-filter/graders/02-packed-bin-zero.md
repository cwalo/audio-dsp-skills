---
type: llm
focus: trace
weight: 1
---

FIX.md identifies that bin 0 of vDSP's packed real FFT holds DC in realp[0] and Nyquist in imagp[0], so multiplying it as an ordinary complex number with vDSP_zvmul is wrong, and the fixed code handles bin 0 separately
