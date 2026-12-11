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
    double b0, b1, b2, a1, a2;
    double z1[2], z2[2];
} MREQFilter;

typedef struct {
    MREQFilter filters[MREQBandCount];
    unsigned count;
    double gain;
} MREQBank;

typedef struct {
    // One control-queue writer. Only the audio callback mutates the filter banks while running.
    atomic_uint revision;
    atomic_bool enabled;
    _Atomic float preamp;
    _Atomic float bands[MREQBandCount];
    unsigned appliedRevision;
    MREQBank banks[2];
    unsigned currentBank, fadeRemaining, fadeLength;
    double sampleRate;
} MREqualizer;

float MREQClampGain(float gain);
void MREQInit(MREqualizer *eq);
void MREQSetSettings(MREqualizer *eq, MREQSettings settings);
void MREQPrepare(MREqualizer *eq, double sampleRate);
void MREQBeginBlock(MREqualizer *eq);
void MREQProcess(MREqualizer *eq, float samples[2]);
