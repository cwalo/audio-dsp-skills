---
type: llm
focus: trace
weight: 1
---

review.md flags the signed modulo '(writeIndex - delaySamples) % delayBuffer.count' as producing a negative index (crash/out-of-bounds read)
