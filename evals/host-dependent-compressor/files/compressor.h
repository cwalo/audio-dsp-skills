#pragma once
#include <algorithm>
#include <cmath>

// Stereo bus compressor: linked RMS detector, quadratic soft knee, dB-domain attack/release, makeup gain.
// prepare() off the audio thread; process() on it. Parameters are set between process() calls.
class BusCompressor {
public:
    void prepare(double sampleRate) {
        fs = sampleRate;
        updateCoefficients();
        envDb = 0.0;
    }
    void setThresholdDb(double t) { thresholdDb = std::clamp(t, -60.0, 0.0); }
    void setRatio(double r)       { ratio = std::clamp(r, 1.0, 20.0); }
    void setKneeDb(double k)      { kneeDb = std::clamp(k, 0.0, 24.0); }
    void setAttackMs(double a)    { attackMs = std::max(a, 0.1); updateCoefficients(); }
    void setReleaseMs(double r)   { releaseMs = std::max(r, 1.0); updateCoefficients(); }
    void setMakeupDb(double m)    { makeupDb = m; }

    // In-place, non-interleaved stereo.
    void process(float* left, float* right, int numSamples) {
        if (numSamples <= 0) return;

        // Linked RMS level of this block.
        double sum = 0.0;
        for (int i = 0; i < numSamples; ++i)
            sum += 0.5 * (double(left[i]) * left[i] + double(right[i]) * right[i]);
        const double rms = std::sqrt(sum / numSamples);
        const double levelDb = 20.0 * std::log10(rms + 1e-12);
        const double targetGrDb = staticCurve(levelDb) - levelDb;   // <= 0

        for (int i = 0; i < numSamples; ++i) {
            const double c = (targetGrDb < envDb) ? attackCoeff : releaseCoeff;
            envDb = c * envDb + (1.0 - c) * targetGrDb;
            const float g = (float)std::pow(10.0, (envDb + makeupDb) / 20.0);
            left[i] *= g;
            right[i] *= g;
        }
    }

private:
    double staticCurve(double x) const {
        const double T = thresholdDb, R = ratio, W = kneeDb;
        if (W > 0.0 && std::abs(x - T) <= W / 2.0)
            return x + (1.0 / R - 1.0) * (x - T + W / 2.0) * (x - T + W / 2.0) / (4.0 * W);
        if (x < T) return x;
        return T + (x - T) / R;
    }
    void updateCoefficients() {
        attackCoeff  = std::exp(-1.0 / (attackMs * 0.001 * fs));
        releaseCoeff = std::exp(-1.0 / (releaseMs * 0.001 * fs));
    }

    double fs = 48000.0;
    double thresholdDb = -18.0, ratio = 4.0, kneeDb = 6.0, attackMs = 10.0, releaseMs = 100.0, makeupDb = 0.0;
    double attackCoeff = 0.0, releaseCoeff = 0.0;
    double envDb = 0.0;
};
