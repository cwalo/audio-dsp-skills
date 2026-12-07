#pragma once
#include <cmath>
#include <vector>

// Simple mono chorus. prepare() is called by the host; process() on the audio thread.
class Chorus {
public:
    void prepare(double sampleRate) {
        fs = sampleRate;
        buffer.assign(2048, 0.0f);
        writePos = 0;
    }
    void setRate(float hz) { rate = hz; }          // UI: 0.1 .. 5 Hz
    void setDepthMs(float ms) { depthMs = ms; }    // UI: 0 .. 10 ms

    void process(float* data, int numSamples) {
        for (int i = 0; i < numSamples; ++i) {
            buffer[writePos] = data[i];

            lfoPhase += rate / fs;
            if (lfoPhase >= 1.0) lfoPhase -= 1.0;
            float delayMs = baseMs + depthMs * std::sin(2.0 * M_PI * lfoPhase);
            float d = delayMs * 0.001f * (float)fs;
            if (d < 1.0f) d = 0.0f;  // can't read the future

            int di = (int)d;
            float frac = d - di;
            int r0 = (writePos - di) % (int)buffer.size();
            int r1 = (writePos - di - 1) % (int)buffer.size();
            float wet = buffer[r0] * (1.0f - frac) + buffer[r1] * frac;

            data[i] = 0.5f * data[i] + 0.5f * wet;
            writePos = (writePos + 1) % (int)buffer.size();
        }
    }

private:
    double fs = 44100.0;
    std::vector<float> buffer;
    int writePos = 0;
    float rate = 0.8f, depthMs = 3.0f, baseMs = 2.0f;
    double lfoPhase = 0.0;
};
