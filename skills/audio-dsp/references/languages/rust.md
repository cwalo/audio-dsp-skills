# Rust

Ownership makes data races hard, but it doesn't make code real-time safe: allocation, deallocation, locks and panics
are all one innocent-looking call away. The rules in `realtime-and-topology.md` apply unchanged; this file maps them to
Rust.

## Real-time traps

| Trap | Where it hides | Do instead |
|---|---|---|
| Heap allocation | `Vec::push`/`resize`/`collect`, `vec![]`, `String`/`format!`, `Box::new`, cloning a `Vec` or `Arc` payload | Allocate in `initialize`/`prepare`; reuse buffers; `ArrayVec`-style fixed capacity |
| Deallocation | dropping the last `Box`/`Vec`/`Arc` on the audio thread (including when replacing a field: the old value drops) | Send retired values to another thread (e.g. via an SPSC queue) or use a deferred-drop collector (`basedrop`) |
| Locks | `Mutex`, `RwLock`, `std::sync::mpsc` (may allocate/block), logging macros with global locks | Atomics (`AtomicU32` holding `f32::to_bits`, or `atomic_float`); SPSC queues such as `rtrb` |
| Panics | slice indexing out of bounds, integer overflow in debug builds, `unwrap()`; a panic in a plugin callback aborts the host or crosses FFI | Prove bounds once and mask indices; `wrapping_sub` with `& mask`; no `unwrap` on the audio path |
| Denormals | IIR and reverb tails decaying into subnormals | `no_denormals` crate (sets FTZ/DAZ around the callback), plus explicit flushing of feedback state |

`(write - delay) % len` on `usize` underflows (panics in debug, wraps to a huge number in release); with `isize`,
`%` keeps the sign like C. Use `write.wrapping_sub(delay) & mask` with a power-of-two buffer.

## Tooling

- `assert_no_alloc`: a global allocator that aborts (or logs) on any allocation inside a marked region; nih-plug
  enables it for `process()` with its `assert_process_allocs` feature.
- `cargo test --release` for the offline renders (debug builds are far slower and check overflow differently).
- Miri and the thread sanitizer (`RUSTFLAGS=-Zsanitizer=thread`, nightly) for unsafe code around shared buffers.

## Frameworks

- **nih-plug:** `initialize()` is `prepare` (allocate, read `buffer_config.sample_rate` and `max_buffer_size`);
  `reset()`; `process()` runs on the audio thread. Report latency with `context.set_latency_samples()` and call it
  again if it changes. Parameter smoothers (`SmoothingStyle`) give per-sample values — use `next()` per sample, not
  once per block.
- **cpal** (standalone apps): the output callback is the real-time thread; it receives whatever buffer size the
  driver chooses, so sub-block and don't assume a fixed size.

## FFT libraries

`rustfft` and `realfft` are unnormalised in both directions (forward→inverse multiplies by N). `realfft` returns
N/2+1 complex bins with DC and Nyquist as separate (real-valued) bins. Plan FFTs and allocate scratch with
`make_scratch_vec()` in `initialize`, then call the `process_with_scratch` variants on the audio thread.

## SIMD

`std::simd` (nightly) or the `wide` crate for portable vectors; vectorise across channels or voices with a
structure-of-arrays layout (`performance-and-shipping.md`).

## Offline render for the harness

```rust
use std::{env, fs};

fn main() {
    let args: Vec<String> = env::args().collect();              // render in.f32 out.f32 [block]
    let bytes = fs::read(&args[1]).unwrap();
    let mut x: Vec<f32> = bytes.chunks_exact(4).map(|b| f32::from_le_bytes(b.try_into().unwrap())).collect();
    let block: usize = args.get(3).map_or(512, |s| s.parse().unwrap());
    let mut p = Processor::new();
    p.prepare(48_000.0, block);
    p.reset();
    for chunk in x.chunks_mut(block) {
        p.process(chunk);
    }
    let out: Vec<u8> = x.iter().flat_map(|s| s.to_le_bytes()).collect();
    fs::write(&args[2], out).unwrap();
}
```

Measure with `--sr 48000 --channels 1`.
