# C++ (and C)

The code in the other reference files is C++, so this file only covers what is specific to the language and its
ecosystem: real-time traps, the tools that catch them, and how to render a processor offline for
`dsp_harness.py`.

## Real-time traps

| Trap | Where it hides | Do instead |
|---|---|---|
| Heap allocation | `new`, `std::vector::push_back/resize`, `std::string`, `std::function` copies with captures, `std::make_shared`, iostreams | Preallocate in `prepare()`; fixed-capacity containers; plain function pointers or templates for callbacks |
| Deallocation | the last `std::shared_ptr` / `std::unique_ptr` released on the audio thread | Hand retired objects back to a non-RT thread (FIFO of pointers) and free them there |
| Locks | `std::mutex`, `std::lock_guard`, `std::condition_variable`, JUCE `CriticalSection`, logging libraries | `std::atomic` for scalars; SPSC FIFOs (e.g. `moodycamel::ReaderWriterQueue`, JUCE `AbstractFifo`, `farbot::fifo`) for messages |
| Exceptions | anything that can `throw`, including `std::vector::at`, allocation failure | Mark audio paths `noexcept`; no throwing calls reachable from `process()` |
| Undefined behaviour | signed overflow, `(-1) % N`, out-of-bounds `operator[]`, reading uninitialised state | Unsigned index arithmetic with a power-of-two mask; initialise all state in `prepare()`/`reset()` |
| Framework calls | JUCE `MidiKeyboardState::processNextMidiBuffer()`, `MidiMessageCollector::removeNextBlockOfMessages()` (take locks), `setValueNotifyingHost()`, string-keyed `apvts.getRawParameterValue("id")` per block | Cache parameter `std::atomic<float>*` once; route UI events through an SPSC FIFO |

Atomics: `std::atomic<float>` with `memory_order_relaxed` for independent scalar parameters, guarded by
`static_assert(std::atomic<float>::is_always_lock_free)`; `memory_order_release`/`acquire` to publish a pointer
to a newly built object.

Denormals: set flush-to-zero at callback entry — `juce::ScopedNoDenormals`, or `_MM_SET_FLUSH_ZERO_MODE` /
`_MM_SET_DENORMALS_ZERO_MODE` on x86 and the FPCR FZ bit on ARM — and also flush feedback state explicitly
(`if (std::abs(s) < 1e-24) s = 0;`) so offline tests behave like the plugin.

## Tooling

- **RealtimeSanitizer:** `-fsanitize=realtime` (Clang 20+; on macOS use Homebrew LLVM, Xcode's clang doesn't ship
  it) with `[[clang::nonblocking]]` after the parameter list of the audio entry point. Any reachable allocation,
  lock or system call aborts with a stack trace.
- **ASan, UBSan, TSan** on the headless tests (UBSan catches the signed-modulo and overflow bugs above).
- **pluginval** `--strictness-level 10 --rtcheck enabled`, `auval`, `clap-validator`, Steinberg's VST3 validator
  for plugins (`performance-and-shipping.md`).
- Build with `-std=c++20` (or later): `std::clamp`, `std::numbers::pi`, `std::bit_ceil` for power-of-two sizes.

## Frameworks

- **JUCE:** `prepareToPlay(sampleRate, maxBlock)` → `prepare`; `processBlock` → `process`; `setLatencySamples()`
  reports latency; `dsp::ProcessSpec`, `dsp::Oversampling` (reports its own latency — add it to yours), `dsp::FFT`
  (check its scaling with a round-trip test).
- **CLAP / VST3 SDK / iPlug2:** the same split — allocate in activate/setup, never in process; report latency
  through the format's latency API and re-report when it changes.
- **Apple Accelerate (vDSP)** is a C API and behaves the same from C++ as from Swift; its FFT packing and scaling
  are in `spectral.md`.

## FFT libraries

FFTW, PFFFT and KissFFT are unnormalised in both directions (forward→inverse multiplies by N). vDSP's real FFT is
2× forward and unscaled inverse (round trip 2N), with DC and Nyquist packed into bin 0. Prove the convention with a
round-trip test (`spectral.md`).

## Offline render for the harness

Read the stimulus, run the real `process()` with a block schedule, write raw float32:

```cpp
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <vector>

std::vector<float> readF32(const char* path) {
    std::vector<float> v; float s;
    if (FILE* f = std::fopen(path, "rb")) { while (std::fread(&s, 4, 1, f) == 1) v.push_back(s); std::fclose(f); }
    return v;
}
void writeF32(const char* path, const std::vector<float>& v) {
    if (FILE* f = std::fopen(path, "wb")) { std::fwrite(v.data(), 4, v.size(), f); std::fclose(f); }
}

int main(int argc, char** argv) {               // render in.f32 out.f32 [blockSize]
    auto x = readF32(argv[1]);
    const int block = argc > 3 ? std::atoi(argv[3]) : 512;
    Processor p; p.prepare(48000.0, block); p.reset();
    for (size_t pos = 0; pos < x.size(); pos += block)
        p.process(x.data() + pos, (int)std::min<size_t>(block, x.size() - pos));
    writeF32(argv[2], x);
}
```

Measure with `--sr 48000 --channels 1` (raw files carry no header). For the block-size test, read the schedule from
`gen blocks` instead of a fixed `block`.
