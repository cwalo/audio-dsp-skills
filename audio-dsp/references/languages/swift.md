# Swift (Apple platforms)

Swift's convenience features allocate, lock and dispatch dynamically in ways that are invisible at the call site, so
the rules in `realtime-and-topology.md` need a Swift-specific checklist. If an engine- or project-specific
render-thread skill is installed, it takes precedence for plumbing (render blocks, atomics, buffer lists); this file
covers the DSP side.

## Real-time traps

| Trap | Where it hides | Do instead |
|---|---|---|
| Heap allocation | `Array` growth or creation (`[Float](repeating:count:)`), `String` building and interpolation, class instances, closures capturing new context, boxing into `any Protocol`, `Data` | Preallocate in `prepare` with `UnsafeMutablePointer<Float>.allocate` or fixed-capacity buffers; keep the render path on structs and pointers |
| Deallocation / ARC | releasing the last strong reference to a class instance (its `deinit` runs on the render thread); retain/release traffic on class references | Keep DSP state in structs or unmanaged pointers; hand retired objects to another thread |
| Locks | `NSLock`, `OSAllocatedUnfairLock`, `DispatchQueue.sync`, `Mutex`, actors and `await` | `Synchronization.Atomic` (store `Float` as its bit pattern) or C11 atomics; SPSC ring buffers for messages |
| Dynamic dispatch | Objective-C messaging, `@objc` methods, non-final class methods, protocol witnesses on classes | `final` classes or structs, free functions, generics specialised at compile time |
| Logging and I/O | `print`, `os_log`/`Logger`, file access | Count events in atomics; log from a UI timer |
| Integer traps | `+`, `-` overflow traps; array subscripts are bounds-checked and trap | `&+`, `&-` with a power-of-two `& mask`; pointer access in the hot loop once the bounds are proven |

Swift's `%` keeps the sign of the dividend like C's: `(writeIndex - delay) % count` goes negative. Use
`(writeIndex &- delay) & mask`.

Denormals: there is no portable FTZ switch from Swift; flush feedback state explicitly
(`if abs(s) < 1e-24 { s = 0 }`). Apple Silicon handles subnormals faster than x86, but Intel/Rosetta hosts don't.

## Tooling

- Performance annotations `@_noLocks` and `@_noAllocation` (experimental, checked in optimised builds) make the
  compiler reject locks, allocation and ARC traffic in a function and its callees.
- Instruments (Allocations, System Trace) while driving the render path; an allocation counter around the render
  call in tests (interpose `malloc` with a small C helper, or count via `malloc_zone` statistics).
- Thread Sanitizer for UI↔render data races (`-sanitize=thread`).

## Engines and frameworks

- **AVAudioEngine:** `AVAudioSourceNode` / `AVAudioSinkNode` render blocks run on the real-time thread. Nothing
  reports your latency for you: if the processor adds latency, compensate in your own graph.
- **AUv3:** allocate in `allocateRenderResources()`; the render block may be called with up to
  `maximumFramesToRender` frames (more is an error, so sub-block internally if your core has a smaller maximum);
  report latency with the `latency` property (seconds).
- **AudioBufferList:** keep `mDataByteSize` equal to `frameCount * MemoryLayout<Float>.size` when returning.

## Accelerate / vDSP

The C API is the same from Swift and C++. Real FFT (`vDSP_fft_zrip`, `vDSP.FFT`): forward is 2× the DFT, inverse is
unscaled, round trip 2N; bin 0 packs DC in `realp[0]` and Nyquist in `imagp[0]` — multiply those two separately
instead of passing bin 0 to `vDSP_zvmul`. Details in `spectral.md`.

## Offline render for the harness

A small command-line target or test that calls the same `process` the render block calls:

```swift
import Foundation

let input = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
var x = input.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }   // allocation is fine here
let block = CommandLine.arguments.count > 3 ? Int(CommandLine.arguments[3])! : 512
var core = Processor(); core.prepare(sampleRate: 48_000, maxFrames: block); core.reset()
x.withUnsafeMutableBufferPointer { buf in
    var pos = 0
    while pos < buf.count {
        let n = min(block, buf.count - pos)
        core.process(buf.baseAddress! + pos, frameCount: n)
        pos += n
    }
}
try x.withUnsafeBufferPointer { Data(buffer: $0) }.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
```

Build with `swiftc -O main.swift Processor.swift -o render`; measure with `--sr 48000 --channels 1`.
