#include "Equalizer.h"
#include <math.h>
#include <string.h>

const float MREQFrequencies[MREQBandCount] = {31, 63, 125, 250, 500, 1000, 2000, 4000, 8000, 16000};

float MREQClampGain(float gain) {
    return isfinite(gain) ? fminf(MREQMaxGain, fmaxf(-MREQMaxGain, gain)) : 0;
}

void MREQInit(MREqualizer *eq) {
    eq->settings = (MREQSettings){0};
    eq->sampleRate = 0;
    atomic_init(&eq->revision, 0);
    atomic_init(&eq->filterCount, 0);
    atomic_init(&eq->gain, 1);
    for (unsigned i = 0; i < MREQBandCount; i++) {
        MREQPublishedCoefficients *c = &eq->coefficients[i];
        atomic_init(&c->b0, 1);
        atomic_init(&c->b1, 0);
        atomic_init(&c->b2, 0);
        atomic_init(&c->a2, 0);
    }
}

static void ConfigureBank(MREQBank *bank, MREQSettings settings, double sampleRate) {
    *bank = (MREQBank){.gain = 1};
    if (!settings.enabled) return;
    bank->gain = pow(10, settings.preamp / 20.0);
    for (unsigned i = 0; i < MREQBandCount; i++) {
        if (settings.bands[i] == 0 || MREQFrequencies[i] >= sampleRate / 2) continue;
        // Peaking biquad from the Audio EQ Cookbook, normalized by a0.
        double a = pow(10, settings.bands[i] / 40.0);
        double w = 2 * M_PI * MREQFrequencies[i] / sampleRate;
        double alpha = sin(w) / (2 * 1.4);
        double a0 = 1 + alpha / a;
        double b1 = -2 * cos(w) / a0;
        bank->filters[bank->count++].coefficients = (MREQCoefficients){
            .b0 = (1 + alpha * a) / a0,
            .b1 = b1,
            .b2 = (1 - alpha * a) / a0,
            .a2 = (1 - alpha / a) / a0,
        };
    }
}

static void PublishBank(MREqualizer *eq, const MREQBank *bank) {
    // An odd revision marks a write in progress. The renderer never waits for a write to finish.
    atomic_fetch_add(&eq->revision, 1);
    atomic_store(&eq->filterCount, bank->count);
    atomic_store(&eq->gain, bank->gain);
    for (unsigned i = 0; i < bank->count; i++) {
        const MREQCoefficients *c = &bank->filters[i].coefficients;
        MREQPublishedCoefficients *published = &eq->coefficients[i];
        atomic_store(&published->b0, c->b0);
        atomic_store(&published->b1, c->b1);
        atomic_store(&published->b2, c->b2);
        atomic_store(&published->a2, c->a2);
    }
    atomic_fetch_add(&eq->revision, 1);
}

void MREQSetSettings(MREqualizer *eq, MREQSettings settings) {
    settings.preamp = MREQClampGain(settings.preamp);
    for (unsigned i = 0; i < MREQBandCount; i++) settings.bands[i] = MREQClampGain(settings.bands[i]);
    eq->settings = settings;
    if (eq->sampleRate <= 0) return;
    MREQBank bank;
    ConfigureBank(&bank, settings, eq->sampleRate);
    PublishBank(eq, &bank);
}

void MREQPrepare(MREqualizer *eq, double sampleRate) {
    eq->sampleRate = sampleRate;
    eq->fadeLength = (unsigned)fmax(1, sampleRate * 0.02);
    eq->fadeRemaining = 0;
    eq->currentBank = 0;
    ConfigureBank(&eq->banks[0], eq->settings, sampleRate);
    eq->appliedRevision = atomic_load(&eq->revision);
}

static bool HasSameFilters(const MREQBank *a, const MREQBank *b) {
    if (a->count != b->count || a->gain != b->gain) return false;
    for (unsigned i = 0; i < a->count; i++) {
        if (memcmp(&a->filters[i].coefficients, &b->filters[i].coefficients, sizeof(MREQCoefficients))) return false;
    }
    return true;
}

void MREQBeginBlock(MREqualizer *eq) {
    unsigned revision = atomic_load(&eq->revision);
    if (eq->fadeRemaining || (revision & 1) || revision == eq->appliedRevision) return;
    MREQBank bank = {.count = atomic_load(&eq->filterCount), .gain = atomic_load(&eq->gain)};
    for (unsigned i = 0; i < bank.count; i++) {
        MREQPublishedCoefficients *c = &eq->coefficients[i];
        bank.filters[i].coefficients = (MREQCoefficients){
            .b0 = atomic_load(&c->b0), .b1 = atomic_load(&c->b1), .b2 = atomic_load(&c->b2), .a2 = atomic_load(&c->a2),
        };
    }
    if (revision != atomic_load(&eq->revision)) return;
    eq->appliedRevision = revision;
    if (HasSameFilters(&eq->banks[eq->currentBank], &bank)) return;
    eq->banks[1 - eq->currentBank] = bank;
    eq->fadeRemaining = eq->fadeLength;
}

static double ApplyBank(MREQBank *bank, double sample, unsigned channel) {
    sample *= bank->gain;
    for (unsigned i = 0; i < bank->count; i++) {
        MREQFilter *filter = &bank->filters[i];
        MREQCoefficients c = filter->coefficients;
        double next = c.b0 * sample + filter->z1[channel];
        filter->z1[channel] = c.b1 * (sample - next) + filter->z2[channel];
        filter->z2[channel] = c.b2 * sample - c.a2 * next;
        sample = next;
    }
    return sample;
}

void MREQProcess(MREqualizer *eq, float samples[2], float outputGain) {
    MREQBank *current = &eq->banks[eq->currentBank];
    if (!eq->fadeRemaining && current->count == 0 && current->gain == 1 && outputGain == 1) return;
    MREQBank *next = &eq->banks[1 - eq->currentBank];
    double mix = eq->fadeRemaining ? 1 - (double)eq->fadeRemaining / eq->fadeLength : 0;
    for (unsigned channel = 0; channel < 2; channel++) {
        double dry = samples[channel];
        double wet = ApplyBank(current, dry, channel);
        if (eq->fadeRemaining) wet += mix * (ApplyBank(next, dry, channel) - wet);
        samples[channel] = (float)(wet * outputGain);
    }
    if (eq->fadeRemaining && --eq->fadeRemaining == 0) eq->currentBank = 1 - eq->currentBank;
}
