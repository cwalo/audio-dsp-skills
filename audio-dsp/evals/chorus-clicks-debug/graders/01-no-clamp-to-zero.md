---
type: llm
focus: trace
weight: 1
---

The fix removes the clamp of the delay to 0 (sample dropping/discontinuity when depth exceeds the base delay) and instead guarantees a minimum delay, e.g. base delay >= depth + an interpolation guard
