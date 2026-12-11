#include "Equalizer.h"
#include <math.h>

const float MREQFrequencies[MREQBandCount] = {31, 63, 125, 250, 500, 1000, 2000, 4000, 8000, 16000};

float MREQClampGain(float gain) {
    return isfinite(gain) ? fminf(MREQMaxGain, fmaxf(-MREQMaxGain, gain)) : 0;
}

void MREQInit(MREqualizer *eq) {
    atomic_init(&eq->revision, 0);
    atomic_init(&eq->enabled, false);
    atomic_init(&eq->preamp, 0);
    for (unsigned i = 0; i < MREQBandCount; i++) atomic_init(&eq->bands[i], 0);
}

void MREQSetSettings(MREqualizer *eq, MREQSettings settings) {
    // The odd revision tells the renderer to leave its current settings in place.
    atomic_fetch_add(&eq->revision, 1);
    atomic_store(&eq->enabled, settings.enabled);
    atomic_store(&eq->preamp, MREQClampGain(settings.preamp));
    for (unsigned i = 0; i < MREQBandCount; i++) atomic_store(&eq->bands[i], MREQClampGain(settings.bands[i]));
    atomic_fetch_add(&eq->revision, 1);
}

static MREQSettings ReadSettings(const MREqualizer *eq) {
    MREQSettings settings = {.enabled = atomic_load(&eq->enabled), .preamp = atomic_load(&eq->preamp)};
    for (unsigned i = 0; i < MREQBandCount; i++) settings.bands[i] = atomic_load(&eq->bands[i]);
    return settings;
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
        bank->filters[bank->count++] = (MREQFilter){
            .b0 = (1 + alpha * a) / a0,
            .b1 = b1,
            .b2 = (1 - alpha * a) / a0,
            .a1 = b1,
            .a2 = (1 - alpha / a) / a0,
        };
    }
}

void MREQPrepare(MREqualizer *eq, double sampleRate) {
    eq->sampleRate = sampleRate;
    eq->fadeLength = (unsigned)fmax(1, sampleRate * 0.02);
    eq->fadeRemaining = 0;
    eq->currentBank = 0;
    eq->appliedRevision = atomic_load(&eq->revision);
    ConfigureBank(&eq->banks[0], ReadSettings(eq), sampleRate);
}

void MREQBeginBlock(MREqualizer *eq) {
    unsigned revision = atomic_load(&eq->revision);
    if (eq->fadeRemaining || (revision & 1) || revision == eq->appliedRevision) return;
    MREQSettings settings = ReadSettings(eq);
    if (revision != atomic_load(&eq->revision)) return;
    eq->appliedRevision = revision;
    ConfigureBank(&eq->banks[1 - eq->currentBank], settings, eq->sampleRate);
    eq->fadeRemaining = eq->fadeLength;
}

static double ApplyBank(MREQBank *bank, double sample, unsigned channel) {
    sample *= bank->gain;
    for (unsigned i = 0; i < bank->count; i++) {
        MREQFilter *filter = &bank->filters[i];
        double next = filter->b0 * sample + filter->z1[channel];
        filter->z1[channel] = filter->b1 * sample - filter->a1 * next + filter->z2[channel];
        filter->z2[channel] = filter->b2 * sample - filter->a2 * next;
        sample = next;
    }
    return sample;
}

void MREQProcess(MREqualizer *eq, float samples[2]) {
    MREQBank *current = &eq->banks[eq->currentBank];
    if (!eq->fadeRemaining && current->count == 0 && current->gain == 1) return;
    MREQBank *next = &eq->banks[1 - eq->currentBank];
    double mix = eq->fadeRemaining ? 1 - (double)eq->fadeRemaining / eq->fadeLength : 0;
    for (unsigned channel = 0; channel < 2; channel++) {
        double dry = samples[channel];
        double wet = ApplyBank(current, dry, channel);
        if (eq->fadeRemaining) wet += mix * (ApplyBank(next, dry, channel) - wet);
        samples[channel] = (float)wet;
    }
    if (eq->fadeRemaining && --eq->fadeRemaining == 0) eq->currentBank = 1 - eq->currentBank;
}
