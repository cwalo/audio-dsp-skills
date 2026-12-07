#pragma once
#include <algorithm>
#include <cmath>

// Mono "warm" saturator: anti-aliased tanh (ADAA1), drive 1..10, dry/wet mix.
// prepare() off the audio thread; process() on it. Parameters may be set between process() calls.
class Saturator {
public:
    void prepare(double sampleRate) {
        fs = sampleRate;
        smoothCoeff = std::exp(-1.0 / (0.010 * fs));   // 10 ms parameter smoothing
        reset();
    }
    void reset() {
        prevU = 0.0;
        drive = targetDrive;
        mix = targetMix;
    }
    void setDrive(float d) { targetDrive = std::clamp((double)d, 1.0, 10.0); }
    void setMix(float m)   { targetMix = std::clamp((double)m, 0.0, 1.0); }

    void process(float* data, int numSamples) {
        for (int i = 0; i < numSamples; ++i) {
            drive = smoothCoeff * drive + (1.0 - smoothCoeff) * targetDrive;
            mix   = smoothCoeff * mix   + (1.0 - smoothCoeff) * targetMix;

            const double dry = data[i];
            const double u = dry * drive;
            const double du = u - prevU;
            double sat;
            if (std::abs(du) > 1e-6)
                sat = (logCoshSafe(u) - logCoshSafe(prevU)) / du;   // ADAA1: mean of tanh over [prevU, u]
            else
                sat = std::tanh(0.5 * (u + prevU));
            prevU = u;

            const double wet = sat / std::tanh(drive);              // full-scale peaks stay near 0 dBFS
            data[i] = (float)((1.0 - mix) * dry + mix * wet);
        }
    }

private:
    static double logCoshSafe(double x) {                           // ln(cosh x) without overflow
        const double ax = std::abs(x);
        return ax + std::log1p(std::exp(-2.0 * ax)) - 0.69314718055994530942;
    }

    double fs = 48000.0, smoothCoeff = 0.0;
    double drive = 1.0, mix = 1.0, targetDrive = 1.0, targetMix = 1.0;
    double prevU = 0.0;
};
