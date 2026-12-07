---
type: llm
focus: trace
weight: 1
---

The per-block process/render function performs no heap allocation (no array creation, append or resizing inside it); buffers are preallocated
