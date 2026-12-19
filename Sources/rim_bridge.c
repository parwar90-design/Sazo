#include "rim_bridge.h"
#include <dlfcn.h>
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>

// ---- MultitouchSupport (private) -------------------------------------------

typedef struct { float x, y; } MTPoint;
typedef struct { MTPoint pos; MTPoint vel; } MTReadout;

typedef struct {
    int frame;
    double timestamp;
    int identifier;
    int state;
    int fingerId;
    int handId;
    MTReadout normalized;
    float size;
    int zero1;
    float angle;
    float majorAxis;
    float minorAxis;
    MTReadout mm;
    int zero2[2];
    float unk2;
} MTFinger;

typedef void *MTDeviceRef;
typedef int (*MTContactCallbackFn)(MTDeviceRef, MTFinger *, int, double, int);
typedef CFArrayRef (*MTDeviceCreateListFn)(void);
typedef void (*MTRegisterFn)(MTDeviceRef, MTContactCallbackFn);
typedef void (*MTDeviceStartFn)(MTDeviceRef, int);
typedef void (*MTDeviceStopFn)(MTDeviceRef);

static MTDeviceCreateListFn mtCreateList;
static MTRegisterFn mtRegister;
static MTRegisterFn mtUnregister;
static MTDeviceStartFn mtStart;
static MTDeviceStopFn mtStop;

static RimTouchCallback gCallback = NULL;
static CFArrayRef gDevices = NULL;

static int rim_contact(MTDeviceRef device, MTFinger *fingers, int count, double ts, int frame) {
    (void)frame;
    if (!gCallback) return 0;
    RimTouch touches[RIM_MAX_TOUCHES];
    int n = count < RIM_MAX_TOUCHES ? count : RIM_MAX_TOUCHES;
    if (n < 0) n = 0;
    for (int i = 0; i < n; i++) {
        touches[i].identifier = fingers[i].identifier;
        touches[i].state = fingers[i].state;
        touches[i].x = fingers[i].normalized.pos.x;
        touches[i].y = fingers[i].normalized.pos.y;
    }
    gCallback((uintptr_t)device, touches, n, ts);
    return 0;
}

static int load_multitouch(void) {
    static int loaded = 0;
    if (loaded) return 1;
    void *h = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW);
    if (!h) return 0;
    mtCreateList = (MTDeviceCreateListFn)dlsym(h, "MTDeviceCreateList");
    mtRegister = (MTRegisterFn)dlsym(h, "MTRegisterContactFrameCallback");
    mtUnregister = (MTRegisterFn)dlsym(h, "MTUnregisterContactFrameCallback");
    mtStart = (MTDeviceStartFn)dlsym(h, "MTDeviceStart");
    mtStop = (MTDeviceStopFn)dlsym(h, "MTDeviceStop");
    if (!mtCreateList || !mtRegister || !mtStart) return 0;
    loaded = 1;
    return 1;
}

static void stop_all(void) {
    if (!gDevices) return;
    CFIndex n = CFArrayGetCount(gDevices);
    for (CFIndex i = 0; i < n; i++) {
        MTDeviceRef d = (MTDeviceRef)CFArrayGetValueAtIndex(gDevices, i);
        if (mtUnregister) mtUnregister(d, rim_contact);
        if (mtStop) mtStop(d);
    }
    CFRelease(gDevices);
    gDevices = NULL;
}

static int32_t start_all(void) {
    gDevices = mtCreateList();
    if (!gDevices) return 0;
    CFIndex n = CFArrayGetCount(gDevices);
    for (CFIndex i = 0; i < n; i++) {
        MTDeviceRef d = (MTDeviceRef)CFArrayGetValueAtIndex(gDevices, i);
        mtRegister(d, rim_contact);
        mtStart(d, 0);
    }
    return (int32_t)n;
}

int32_t rim_start_touches(RimTouchCallback callback) {
    if (!load_multitouch()) return -1;
    gCallback = callback;
    stop_all();
    return start_all();
}

int32_t rim_restart_touches(void) {
    if (!load_multitouch() || !gCallback) return -1;
    stop_all();
    return start_all();
}

// ---- DisplayServices (private) ----------------------------------------------

typedef int (*DSGetFn)(CGDirectDisplayID, float *);
typedef int (*DSSetFn)(CGDirectDisplayID, float);
static DSGetFn dsGet;
static DSSetFn dsSet;

static int load_display_services(void) {
    static int loaded = 0;
    if (loaded) return 1;
    void *h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW);
    if (!h) return 0;
    dsGet = (DSGetFn)dlsym(h, "DisplayServicesGetBrightness");
    dsSet = (DSSetFn)dlsym(h, "DisplayServicesSetBrightness");
    if (!dsGet || !dsSet) return 0;
    loaded = 1;
    return 1;
}

static CGDirectDisplayID builtin_display(void) {
    CGDirectDisplayID ids[16];
    uint32_t count = 0;
    if (CGGetOnlineDisplayList(16, ids, &count) == kCGErrorSuccess) {
        for (uint32_t i = 0; i < count; i++) {
            if (CGDisplayIsBuiltin(ids[i])) return ids[i];
        }
    }
    return CGMainDisplayID();
}

float rim_get_brightness(void) {
    if (!load_display_services()) return -1;
    float b = 0;
    if (dsGet(builtin_display(), &b) != 0) return -1;
    return b;
}

int32_t rim_set_brightness(float value) {
    if (!load_display_services()) return -1;
    if (value < 0) value = 0;
    if (value > 1) value = 1;
    return dsSet(builtin_display(), value);
}
