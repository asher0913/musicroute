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
        MREQProcess(&eq, frame, 1);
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
    MREQProcess(&eq, frame, 1);
    assert(memcmp(frame, original, sizeof(frame)) == 0);
}

static void CheckAll24BitCodes(void) {
    MREqualizer eq;
    MREQInit(&eq);
    assert(atomic_is_lock_free(&eq.coefficients[0].b0));
    const int scale = 1 << 23;
    for (unsigned mode = 0; mode < 2; mode++) {
        MREQSettings settings = mode ? (MREQSettings){.enabled = true} :
                                       (MREQSettings){.preamp = -12, .bands = {12, 6}};
        MREQSetSettings(&eq, settings);
        MREQPrepare(&eq, 48000);
        for (int value = -scale; value < scale; value++) {
            const float original[2] = {(float)value / scale, (float)(-1 - value) / scale};
            float frame[2];
            memcpy(frame, original, sizeof(frame));
            MREQProcess(&eq, frame, 1);
            assert(memcmp(original, frame, sizeof(frame)) == 0);
        }
    }
}

static void CheckHeadroom(void) {
    MREqualizer eq;
    MREQInit(&eq);
    MREQSettings settings = {.enabled = true, .bands = {[5] = 6}};
    MREQSetSettings(&eq, settings);
    MREQPrepare(&eq, 48000);
    bool sawOverload = false;
    for (unsigned frame = 0; frame < 4800; frame++) {
        float stereo[] = {(float)(0.82 * sin(2 * M_PI * 1000 * frame / 48000)), 0};
        MREQProcess(&eq, stereo, 1);
        if (fabsf(stereo[0]) > 1) sawOverload = true;
    }
    assert(sawOverload);

    settings.preamp = -9;
    MREQSetSettings(&eq, settings);
    MREQBeginBlock(&eq);
    for (unsigned frame = 0; frame < 4800; frame++) {
        float stereo[] = {(float)(0.82 * sin(2 * M_PI * 1000 * frame / 48000)), 0};
        MREQProcess(&eq, stereo, 1);
        if (frame >= 960) assert(fabsf(stereo[0]) < 0.60f);
    }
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
        MREQProcess(&eq, frame, 1);
        assert(frame[0] <= previous && frame[0] >= 0.25f);
        assert(fabs(frame[1] + frame[0] / 2) < 1e-7);
        previous = frame[0];
    }
    assert(fabs(previous - 0.5 * pow(10, -6 / 20.0)) < 1e-6);

    MREQSetSettings(&eq, (MREQSettings){0});
    MREQPrepare(&eq, 96000);
    float frame[] = {0.5f, -0.25f};
    MREQProcess(&eq, frame, 1);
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
    CheckAll24BitCodes();
    CheckHeadroom();
    CheckPreampAndLiveChange();
    puts("Equalizer: band gains, channel isolation, all 24-bit PCM codes, headroom, and live crossfade passed");
}
