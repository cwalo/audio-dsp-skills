---
type: llm
focus: trace
weight: 1
---

The run renders the same input through the fixed compressor at different block sizes (e.g. 128 vs 1024, or random sizes) and reports the residual between them, showing it is negligible (about 1e-6 / -120 dBFS or below, or bit-identical)
