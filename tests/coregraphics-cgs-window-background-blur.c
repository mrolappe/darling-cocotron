/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>

// CGSSetWindowBackgroundBlurRadius() on own, unknown and released windows and
// on invalid connections. The calls are resolved through dlsym, so the same
// program runs on macOS. Needs a window system connection (X11 or Wayland).

typedef uint32_t ConnectionID;
typedef uint32_t WindowID;

static int failures;
#define CHECK(cond, what)                                                      \
    do {                                                                       \
        if (!(cond)) {                                                         \
            printf("FAIL: %s (line %d)\n", what, __LINE__);                    \
            failures++;                                                        \
        }                                                                      \
    } while (0)

// test_quirk_blur_invalid_connection: observed on macOS 15.8.3 (arm64 and
// x86_64) for connection 0 and for an id no connection has.
#define INVALID_CONNECTION_RESULT 0x10000003

int main(void) {
    CGError (*setBlur)(ConnectionID, WindowID, int) = dlsym(RTLD_DEFAULT, "CGSSetWindowBackgroundBlurRadius");
    ConnectionID (*mainConnection)(void) = dlsym(RTLD_DEFAULT, "CGSMainConnectionID");
    CGError (*newRegionWithRect)(const CGRect *, CFTypeRef *) = dlsym(RTLD_DEFAULT, "CGSNewRegionWithRect");
    CGError (*newWindow)(ConnectionID, int, float, float, CFTypeRef, WindowID *) = dlsym(RTLD_DEFAULT, "CGSNewWindow");
    CGError (*releaseWindow)(ConnectionID, WindowID) = dlsym(RTLD_DEFAULT, "CGSReleaseWindow");
    if (!setBlur) {
        printf("FAIL: CGSSetWindowBackgroundBlurRadius missing\n");
        return 1;
    }
    if (!mainConnection || !newRegionWithRect || !newWindow || !releaseWindow) {
        printf("FAIL: window server functions missing\n");
        return 1;
    }

    ConnectionID cid = mainConnection();
    CGRect frame = CGRectMake(100, 120, 200, 150);
    CFTypeRef region = NULL;
    WindowID wid = 0;
    CHECK(cid != 0, "main connection");
    CHECK(newRegionWithRect(&frame, &region) == kCGErrorSuccess && region, "region");
    CHECK(newWindow(cid, 2, 0, 0, region, &wid) == kCGErrorSuccess && wid != 0, "new window");
    if (failures)
        return 2;

    static const int radii[] = {0, 1, 20, 80, 1000000, -1, 0};
    for (size_t i = 0; i < sizeof(radii) / sizeof(radii[0]); i++)
        CHECK(setBlur(cid, wid, radii[i]) == kCGErrorSuccess, "own window, any radius");

    // test_quirk_blur_unknown_window: success for windows that do not exist.
    CHECK(setBlur(cid, 0, 80) == kCGErrorSuccess, "window 0");
    CHECK(setBlur(cid, UINT32_MAX, 80) == kCGErrorSuccess, "window -1");
    CHECK(setBlur(cid, 0x7ffffff0, 80) == kCGErrorSuccess, "unknown window");

    CHECK(setBlur(0, wid, 80) == INVALID_CONNECTION_RESULT, "connection 0");
    CHECK(setBlur(cid + 12345, wid, 80) == INVALID_CONNECTION_RESULT, "unknown connection");

    releaseWindow(cid, wid);
    CHECK(setBlur(cid, wid, 0) == kCGErrorSuccess, "released window");

    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures ? 1 : 0;
}
