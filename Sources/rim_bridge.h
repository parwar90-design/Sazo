// Small C layer: reads raw trackpad touches and sets screen brightness.
// Both use private macOS frameworks, loaded at runtime with dlopen.
#ifndef RIM_BRIDGE_H
#define RIM_BRIDGE_H

#include <stdint.h>

#define RIM_MAX_TOUCHES 16

typedef struct {
    int32_t identifier; // stays the same for one finger while it is down
    int32_t state;      // 4 = touch starts, 5 = touching, 6+ = lifting
    float x;            // 0 = left edge, 1 = right edge
    float y;            // 0 = bottom edge, 1 = top edge
} RimTouch;

typedef void (*RimTouchCallback)(uintptr_t device, const RimTouch *touches, int32_t count, double timestamp);

// Starts listening to every trackpad. Returns how many were found (-1 = framework missing).
int32_t rim_start_touches(RimTouchCallback callback);
// Stops and starts again (used after the Mac wakes up).
int32_t rim_restart_touches(void);

// Built-in display brightness, 0...1. Returns -1 if it can't be read.
float rim_get_brightness(void);
int32_t rim_set_brightness(float value);

#endif
