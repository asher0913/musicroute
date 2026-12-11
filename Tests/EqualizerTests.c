#include "Equalizer.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static double MeasureGain(double sampleRate, unsigned band, float gain) {
    MREqualizer eq;
    MREQInit(&eq);
    MREQSettings settings = {.enabled = true};
    settings.bands[band] = gain;
    MREQSetSettings(&eq, settings);
    MREQPrepare(&eq, sampleRate);

    double inputEnergy = 0, outputEnergy = 0;
    unsigned count = (unsigned)sampleRate;
    for (unsigned i = 0; i < count; i++) {
        float input = (float)(0.1 * sin(2 * M_PI * MREQFrequencies[band] * i / sampleRate));
        float frame[2] = {input, 0};
        MREQProcess(&eq, frame);
        assert(frame[1] == 0);
        if (i < count / 2) continue;
        inputEnergy += input * input;
        outputEnergy += frame[0] * frame[0];
    }
    return 10 * log10(outputEnergy / inputEnergy);
}

static void CheckBypass(void) {
    MREqualizer eq;
    MREQInit(&eq);
    MREQSettings settings = {.preamp = -12, .bands = {12, 6}};
    MREQSetSettings(&eq, settings);
    MREQPrepare(&eq, 44100);

    const float original[2] = {-0.0f, 0.122f};
    float frame[2];
    memcpy(frame, original, sizeof(frame));
    MREQProcess(&eq, frame);
    assert(memcmp(frame, original, sizeof(frame)) == 0);
}

static void CheckPreampAndLiveChange(void) {
    MREqualizer eq;
    MREQInit(&eq);
    MREQPrepare(&eq, 48000);
    MREQSetSettings(&eq, (MREQSettings){.enabled = true, .preamp = -6});
    MREQBeginBlock(&eq);

    float previous = 0.5f;
    for (unsigned i = 0; i <= 960; i++) {
        float frame[] = {0.5f, -0.25f};
        MREQProcess(&eq, frame);
        assert(frame[0] <= previous && frame[0] >= 0.25f);
        assert(fabs(frame[1] + frame[0] / 2) < 1e-7);
        previous = frame[0];
    }
    assert(fabs(previous - 0.5 * pow(10, -6 / 20.0)) < 1e-6);

    MREQSetSettings(&eq, (MREQSettings){0});
    MREQPrepare(&eq, 96000);
    float frame[] = {0.5f, -0.25f};
    MREQProcess(&eq, frame);
    assert(frame[0] == 0.5f && frame[1] == -0.25f);
}

int main(void) {
    double rates[] = {44100, 48000, 96000, 192000};
    for (unsigned rate = 0; rate < sizeof(rates) / sizeof(rates[0]); rate++) {
        for (unsigned band = 0; band < MREQBandCount; band++) {
            assert(fabs(MeasureGain(rates[rate], band, 6) - 6) < 0.05);
            assert(fabs(MeasureGain(rates[rate], band, -6) + 6) < 0.05);
        }
    }
    CheckBypass();
    CheckPreampAndLiveChange();
    puts("Equalizer: band gains, channel isolation, bypass, preamp, and live crossfade passed");
}
