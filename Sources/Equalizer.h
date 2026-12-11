#pragma once

#include <stdbool.h>
#include <stdatomic.h>

enum { MREQBandCount = 10, MREQMaxGain = 12 };

extern const float MREQFrequencies[MREQBandCount];

typedef struct {
    bool enabled;
    float preamp;
    float bands[MREQBandCount];
} MREQSettings;

typedef struct {
    double b0, b1, b2, a2;
} MREQCoefficients;

typedef struct {
    MREQCoefficients coefficients;
    double z1[2], z2[2];
} MREQFilter;

typedef struct {
    MREQFilter filters[MREQBandCount];
    unsigned count;
    double gain;
} MREQBank;

typedef struct {
    _Atomic double b0, b1, b2, a2;
} MREQPublishedCoefficients;

typedef struct {
    // One control-queue writer computes and publishes coefficients. The render callback owns the histories.
    MREQSettings settings;
    double sampleRate;
    atomic_uint revision;
    atomic_uint filterCount;
    _Atomic double gain;
    MREQPublishedCoefficients coefficients[MREQBandCount];
    unsigned appliedRevision;
    MREQBank banks[2];
    unsigned currentBank, fadeRemaining, fadeLength;
} MREqualizer;

float MREQClampGain(float gain);
void MREQInit(MREqualizer *eq);
void MREQSetSettings(MREqualizer *eq, MREQSettings settings);
void MREQPrepare(MREqualizer *eq, double sampleRate);
void MREQBeginBlock(MREqualizer *eq);
void MREQProcess(MREqualizer *eq, float samples[2], float outputGain);
