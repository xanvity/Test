#import "SGDSPEffects.h"
#import <math.h>
#import <stdlib.h>

struct SGDSP8D {
    double rate;
    double phase;
    double speed;
    double depth;
};

SGDSP8D *SGDSP8DCreate(double rate, double speedHz, double depthPercent) {
    if (!isfinite(rate) || rate < 8000.0 || rate > 384000.0) return NULL;
    SGDSP8D *motion = calloc(1, sizeof *motion);
    if (!motion) return NULL;
    motion->rate = rate;
    SGDSP8DSet(motion, speedHz, depthPercent);
    return motion;
}

void SGDSP8DSet(SGDSP8D *motion, double speedHz, double depthPercent) {
    if (!motion) return;
    motion->speed = fmax(0.05, fmin(0.5, isfinite(speedHz) ? speedHz : 0.12));
    motion->depth = fmax(0.0, fmin(1.0, (isfinite(depthPercent) ? depthPercent : 75.0) / 100.0));
}

void SGDSP8DRun(void *state, float *left, float *right, uint32_t frames) {
    SGDSP8D *motion = state;
    if (!motion || !left || !right || !frames) return;

    const double increment = 2.0 * M_PI * motion->speed / motion->rate;
    double phase = motion->phase;
    for (uint32_t i = 0; i < frames; i++) {
        // Keep the original side information while the centre image moves with a smooth equal-power pan.
        double mid = 0.5 * ((double)left[i] + (double)right[i]);
        double side = 0.5 * ((double)left[i] - (double)right[i]);
        double pan = sin(phase) * motion->depth;
        double angle = pan * (M_PI * 0.25);
        double leftGain = M_SQRT2 * cos(M_PI * 0.25 + angle);
        double rightGain = M_SQRT2 * sin(M_PI * 0.25 + angle);
        left[i] = (float)(mid * leftGain + side);
        right[i] = (float)(mid * rightGain - side);

        phase += increment;
        if (phase >= 2.0 * M_PI) phase -= 2.0 * M_PI;
    }
    motion->phase = phase;
}
