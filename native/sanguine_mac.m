
#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>

#include <mach-o/dyld.h>
#include <limits.h>
#include <unistd.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

@interface SgCaptureBox : NSObject
@property (nonatomic, strong) dispatch_semaphore_t sem;
@property (nonatomic, strong) NSError *error;
@property (nonatomic) CGImageRef image;
@end

@implementation SgCaptureBox
- (instancetype)init {
    self = [super init];
    if (self) {
        _sem = dispatch_semaphore_create(0);
    }
    return self;
}
- (void)dealloc {
    if (_image != NULL) {
        CGImageRelease(_image);
        _image = NULL;
    }
}
@end

@interface SgShareBox : NSObject
@property (nonatomic, strong) dispatch_semaphore_t sem;
@property (nonatomic, strong) SCShareableContent *content;
@property (nonatomic, strong) NSError *error;
@end

@implementation SgShareBox
- (instancetype)init {
    self = [super init];
    if (self) {
        _sem = dispatch_semaphore_create(0);
    }
    return self;
}
@end

static const int64_t SG_TIMEOUT_NS = 15LL * NSEC_PER_SEC;

static void sg_display_pixel_size(CGDirectDisplayID display_id, uint32_t *out_w, uint32_t *out_h) {
    uint32_t w = 0;
    uint32_t h = 0;
    CGDisplayModeRef mode = CGDisplayCopyDisplayMode(display_id);
    if (mode != NULL) {
        size_t pw = CGDisplayModeGetPixelWidth(mode);
        size_t ph = CGDisplayModeGetPixelHeight(mode);
        if (pw > 0 && ph > 0 && pw <= UINT32_MAX && ph <= UINT32_MAX) {
            w = (uint32_t)pw;
            h = (uint32_t)ph;
        }
        CFRelease(mode);
    }
    if (w == 0 || h == 0) {
        CGFloat scale = NSScreen.mainScreen != nil ? NSScreen.mainScreen.backingScaleFactor : 1.0;
        CGRect bounds = CGDisplayBounds(display_id);
        CGFloat pw = bounds.size.width * scale;
        CGFloat ph = bounds.size.height * scale;
        if (pw >= 1.0 && ph >= 1.0 && pw <= (CGFloat)UINT32_MAX && ph <= (CGFloat)UINT32_MAX) {
            w = (uint32_t)pw;
            h = (uint32_t)ph;
        }
    }
    *out_w = w;
    *out_h = h;
}

static BOOL sg_is_permission_error(NSError *error) {
    if (error == nil) {
        return NO;
    }
    if ([error.domain isEqualToString:SCStreamErrorDomain] && error.code == SCStreamErrorUserDeclined) {
        return YES;
    }
    return NO;
}

static void sg_set_meta(uint8_t *meta, size_t meta_len, uint32_t w, uint32_t h) {
    if (meta != NULL && meta_len >= 8) {
        memcpy(meta, &w, sizeof(w));
        memcpy(meta + 4, &h, sizeof(h));
    }
}

/// Pixel width in the high 32 bits, height in the low 32 bits, of one display.
uint64_t sg_display_pixels(uint32_t display_id) {
    @autoreleasepool {
        uint32_t w = 0;
        uint32_t h = 0;
        sg_display_pixel_size(display_id, &w, &h);
        return ((uint64_t)w << 32) | (uint64_t)h;
    }
}

static CGDirectDisplayID sg_cursor_display_id(void) {
    CGDirectDisplayID did = CGMainDisplayID();
    CGEventRef ev = CGEventCreate(NULL);
    if (ev != NULL) {
        CGPoint p = CGEventGetLocation(ev);
        CFRelease(ev);
        CGDirectDisplayID ids[1] = { 0 };
        uint32_t count = 0;
        if (CGGetDisplaysWithPoint(p, 1, ids, &count) == kCGErrorSuccess && count > 0 && ids[0] != 0) {
            did = ids[0];
        }
    }
    return did;
}

static double sg_display_scale(CGDirectDisplayID display_id) {
    CGRect bounds = CGDisplayBounds(display_id);
    uint32_t pw = 0, ph = 0;
    sg_display_pixel_size(display_id, &pw, &ph);
    if (bounds.size.width > 0.0 && pw > 0) {
        return (double)pw / (double)bounds.size.width;
    }
    return 1.0;
}

static void sg_log_capture_error(const char *where, NSError *error) {
    if (error == nil) {
        fprintf(stderr, "screamshot: %s failed without an NSError\n", where);
        return;
    }
    fprintf(stderr, "screamshot: %s failed: %s (domain=%s code=%ld)\n", where,
            error.localizedDescription.UTF8String, error.domain.UTF8String, (long)error.code);
}

static void sg_resolve_self_path(char *out, size_t out_size) {
    char raw[PATH_MAX];
    uint32_t size = (uint32_t)sizeof(raw);
    if (_NSGetExecutablePath(raw, &size) != 0) {
        out[0] = '\0';
        return;
    }
    char resolved[PATH_MAX];
    if (realpath(raw, resolved) == NULL) {
        snprintf(out, out_size, "%s", raw);
    } else {
        snprintf(out, out_size, "%s", resolved);
    }
}

static BOOL sg_should_use_filtered_capture(void) {
    if (getenv("SCREAMSHOT_USE_FILTERED_CAPTURE") != NULL) {
        if (getenv("SCREAMSHOT_GUI_PID") != NULL) return YES;
    }
    return NO;
    if (getenv("SCREAMSHOT_GUI_PID") != NULL) return YES;
    char self_path[PATH_MAX];
    sg_resolve_self_path(self_path, sizeof(self_path));
    if (self_path[0] == '\0') return NO;
    NSArray<NSRunningApplication *> *apps = [[NSWorkspace sharedWorkspace] runningApplications];
    for (NSRunningApplication *app in apps) {
        if (app.processIdentifier == getpid()) continue;
        NSURL *url = app.executableURL;
        if (url == nil) continue;
        char other[PATH_MAX];
        if (realpath(url.path.UTF8String, other) == NULL) continue;
        if (strcmp(other, self_path) == 0) return YES;
    }
    return NO;
}

static int g_capture_include_parent = 0;

static CGImageRef sg_acquire_filtered_rect(CGRect rect, NSError **out_error) {
    SgShareBox *share = [[SgShareBox alloc] init];
    [SCShareableContent getShareableContentWithCompletionHandler:^(SCShareableContent *content, NSError *error) {
        share.content = content;
        share.error = error;
        dispatch_semaphore_signal(share.sem);
    }];
    long waited = dispatch_semaphore_wait(share.sem, dispatch_time(DISPATCH_TIME_NOW, SG_TIMEOUT_NS));
    if (waited != 0 || share.content == nil) {
        if (out_error != NULL) {
            *out_error = share.error != nil ? share.error : [NSError errorWithDomain:@"Screamshot" code:1001
                                                                           userInfo:@{NSLocalizedDescriptionKey: @"shareable content lookup failed"}];
        }
        return NULL;
    }
    CGPoint center = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));
    SCDisplay *display = nil;
    for (SCDisplay *candidate in share.content.displays) {
        CGRect db = CGDisplayBounds(candidate.displayID);
        if (CGRectContainsPoint(db, center)) {
            display = candidate;
            break;
        }
    }
    if (display == nil) {
        for (SCDisplay *candidate in share.content.displays) {
            if (candidate.displayID == CGMainDisplayID()) {
                display = candidate;
                break;
            }
        }
    }
    if (display == nil) display = share.content.displays.firstObject;
    if (display == nil) {
        if (out_error != NULL) {
            *out_error = [NSError errorWithDomain:@"Screamshot" code:1002
                                         userInfo:@{NSLocalizedDescriptionKey: @"no display to capture"}];
        }
        return NULL;
    }
    char self_path[PATH_MAX];
    sg_resolve_self_path(self_path, sizeof(self_path));
    int parent_pid = 0;
    const char *env_pid = getenv("SCREAMSHOT_GUI_PID");
    if (env_pid != NULL) parent_pid = atoi(env_pid);
    NSMutableArray<SCWindow *> *excludedWindows = [NSMutableArray array];
    for (SCWindow *win in share.content.windows) {
        pid_t opid = win.owningApplication != nil ? win.owningApplication.processID : 0;
        if (opid == 0 || opid == getpid()) continue;
        if (win.windowLayer != 0) continue;
        if (!win.onScreen) continue;
        BOOL exclude = NO;
        if (parent_pid > 0 && (int)opid == parent_pid && g_capture_include_parent == 0) exclude = YES;
        if (!exclude && self_path[0] != '\0') {
            NSRunningApplication *ra = [NSRunningApplication runningApplicationWithProcessIdentifier:opid];
            NSURL *url = ra.executableURL;
            if (url != nil) {
                char other[PATH_MAX];
                if (realpath(url.path.UTF8String, other) != NULL && strcmp(other, self_path) == 0) exclude = YES;
            }
        }
        if (exclude) [excludedWindows addObject:win];
    }
    SCContentFilter *filter = [[SCContentFilter alloc] initWithDisplay:display
                                                   excludingWindows:excludedWindows];
    SCStreamConfiguration *config = [[SCStreamConfiguration alloc] init];
    uint32_t pw = 0, ph = 0;
    sg_display_pixel_size(display.displayID, &pw, &ph);
    config.width = (size_t)pw;
    config.height = (size_t)ph;
    config.showsCursor = NO;
    config.capturesAudio = NO;
    config.colorSpaceName = kCGColorSpaceSRGB;
    SgCaptureBox *box = [[SgCaptureBox alloc] init];
    [SCScreenshotManager captureImageWithFilter:filter
                                  configuration:config
                               completionHandler:^(CGImageRef image, NSError *error) {
                                   if (image != NULL) box.image = CGImageRetain(image);
                                   box.error = error;
                                   dispatch_semaphore_signal(box.sem);
                               }];
    waited = dispatch_semaphore_wait(box.sem, dispatch_time(DISPATCH_TIME_NOW, SG_TIMEOUT_NS));
    if (waited != 0 || box.image == NULL) {
        if (out_error != NULL) {
            *out_error = box.error != nil ? box.error : [NSError errorWithDomain:@"Screamshot" code:1001
                                                                       userInfo:@{NSLocalizedDescriptionKey: @"filtered screen capture timed out"}];
        }
        return NULL;
    }
    CGImageRef full = box.image;
    CGRect db = CGDisplayBounds(display.displayID);
    double iw = (double)CGImageGetWidth(full);
    double ih = (double)CGImageGetHeight(full);
    double sx = db.size.width > 0.0 ? iw / db.size.width : 1.0;
    double sy = db.size.height > 0.0 ? ih / db.size.height : 1.0;
    double cx = llround((rect.origin.x - db.origin.x) * sx);
    double cy = llround((rect.origin.y - db.origin.y) * sy);
    double cw = llround(rect.size.width * sx);
    double ch = llround(rect.size.height * sy);
    if (cx < 0.0) { cw += cx; cx = 0.0; }
    if (cy < 0.0) { ch += cy; cy = 0.0; }
    if (cx + cw > iw) cw = iw - cx;
    if (cy + ch > ih) ch = ih - cy;
    if (cw < 1.0 || ch < 1.0) {
        CGImageRelease(full);
        if (out_error != NULL) {
            *out_error = [NSError errorWithDomain:@"Screamshot" code:1002
                                         userInfo:@{NSLocalizedDescriptionKey: @"capture rect is outside the display"}];
        }
        return NULL;
    }
    if (cx == 0.0 && cy == 0.0 && cw == iw && ch == ih) {
        return full;
    }
    CGRect crop = CGRectMake(cx, cy, cw, ch);
    CGImageRef cropped = CGImageCreateWithImageInRect(full, crop);
    CGImageRelease(full);
    return cropped;
}

static CGImageRef sg_acquire_rect(CGRect rect, NSError **out_error) {
    if (@available(macOS 14.0, *)) {
        if (sg_should_use_filtered_capture()) {
            return sg_acquire_filtered_rect(rect, out_error);
        }
    }
    SgCaptureBox *box = [[SgCaptureBox alloc] init];
    if (@available(macOS 15.2, *)) {
        [SCScreenshotManager captureImageInRect:rect
                             completionHandler:^(CGImageRef image, NSError *error) {
                                 if (image != NULL) {
                                     box.image = CGImageRetain(image);
                                 }
                                 box.error = error;
                                 dispatch_semaphore_signal(box.sem);
                             }];
    } else {
        if (out_error != NULL) {
            *out_error = [NSError errorWithDomain:@"Screamshot" code:1000
                                         userInfo:@{NSLocalizedDescriptionKey: @"fullscreen capture requires macOS 15.2 or newer"}];
        }
        return NULL;
    }
    long waited = dispatch_semaphore_wait(box.sem, dispatch_time(DISPATCH_TIME_NOW, SG_TIMEOUT_NS));
    if (waited != 0) {
        if (out_error != NULL) {
            *out_error = [NSError errorWithDomain:@"Screamshot" code:1001
                                         userInfo:@{NSLocalizedDescriptionKey: @"screen capture timed out"}];
        }
        return NULL;
    }
    if (box.error != nil && out_error != NULL) {
        *out_error = box.error;
    }
    return box.image != NULL ? CGImageRetain(box.image) : NULL;
}

static CGImageRef sg_acquire_display_fallback(NSError **out_error) {
    SgShareBox *share = [[SgShareBox alloc] init];
    [SCShareableContent getShareableContentWithCompletionHandler:^(SCShareableContent *content, NSError *error) {
        share.content = content;
        share.error = error;
        dispatch_semaphore_signal(share.sem);
    }];
    long waited = dispatch_semaphore_wait(share.sem, dispatch_time(DISPATCH_TIME_NOW, SG_TIMEOUT_NS));
    if (waited != 0) {
        if (out_error != NULL) {
            *out_error = [NSError errorWithDomain:@"Screamshot" code:1001
                                         userInfo:@{NSLocalizedDescriptionKey: @"shareable content lookup timed out"}];
        }
        return NULL;
    }
    if (share.content == nil) {
        if (out_error != NULL) {
            *out_error = share.error != nil ? share.error : [NSError errorWithDomain:@"Screamshot" code:1002
                                                                           userInfo:@{NSLocalizedDescriptionKey: @"no shareable content"}];
        }
        return NULL;
    }
    CGDirectDisplayID main_id = sg_cursor_display_id();
    SCDisplay *display = nil;
    for (SCDisplay *candidate in share.content.displays) {
        if (candidate.displayID == main_id) {
            display = candidate;
            break;
        }
    }
    if (display == nil) {
        display = share.content.displays.firstObject;
    }
    if (display == nil) {
        if (out_error != NULL) {
            *out_error = [NSError errorWithDomain:@"Screamshot" code:1002
                                         userInfo:@{NSLocalizedDescriptionKey: @"no display to capture"}];
        }
        return NULL;
    }
    SCContentFilter *filter = [[SCContentFilter alloc] initWithDisplay:display excludingWindows:@[]];
    SCStreamConfiguration *config = [[SCStreamConfiguration alloc] init];
    uint32_t pw = 0;
    uint32_t ph = 0;
    sg_display_pixel_size(display.displayID, &pw, &ph);
    config.width = (size_t)pw;
    config.height = (size_t)ph;
    config.showsCursor = NO;
    config.capturesAudio = NO;
    config.colorSpaceName = kCGColorSpaceSRGB;

    SgCaptureBox *box = [[SgCaptureBox alloc] init];
    [SCScreenshotManager captureImageWithFilter:filter
                                  configuration:config
                               completionHandler:^(CGImageRef image, NSError *error) {
                                   if (image != NULL) {
                                       box.image = CGImageRetain(image);
                                   }
                                   box.error = error;
                                   dispatch_semaphore_signal(box.sem);
                               }];
    waited = dispatch_semaphore_wait(box.sem, dispatch_time(DISPATCH_TIME_NOW, SG_TIMEOUT_NS));
    if (waited != 0) {
        if (out_error != NULL) {
            *out_error = [NSError errorWithDomain:@"Screamshot" code:1001
                                         userInfo:@{NSLocalizedDescriptionKey: @"screen capture timed out"}];
        }
        return NULL;
    }
    if (box.error != nil && out_error != NULL) {
        *out_error = box.error;
    }
    return box.image != NULL ? CGImageRetain(box.image) : NULL;
}

/// Pixel width in the high 32 bits, height in the low 32 bits, of the display under the
/// mouse cursor (the fullscreen capture target). Used by Blood to size the RGBA buffer.
uint64_t sg_fullscreen_pixel_size(void) {
    @autoreleasepool {
        uint32_t w = 0;
        uint32_t h = 0;
        sg_display_pixel_size(sg_cursor_display_id(), &w, &h);
        return ((uint64_t)w << 32) | (uint64_t)h;
    }
}

static CGColorSpaceRef sg_capture_srgb(void) {
    static CGColorSpaceRef s_cs = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s_cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    });
    return s_cs;
}

static int32_t sg_emit_captured_image(CGImageRef image, uint8_t *pixels, size_t pixels_len,
                                      uint8_t *meta, size_t meta_len, uint32_t px_x, uint32_t px_y,
                                      BOOL keep_alpha) {
    size_t w = CGImageGetWidth(image);
    size_t h = CGImageGetHeight(image);
    if (w == 0 || h == 0 || w > UINT32_MAX || h > UINT32_MAX) {
        CGImageRelease(image);
        return 2;
    }
    sg_set_meta(meta, meta_len, (uint32_t)w, (uint32_t)h);
    if (meta != NULL && meta_len >= 16) {
        memcpy(meta + 8, &px_x, sizeof(px_x));
        memcpy(meta + 12, &px_y, sizeof(px_y));
    }
    if (h > SIZE_MAX / 4 / w) {
        CGImageRelease(image);
        return 4;
    }
    size_t need = w * h * 4;
    if (pixels_len < need) {
        CGImageRelease(image);
        return 3;
    }
    CGColorSpaceRef colors = sg_capture_srgb();
    if (colors == NULL) {
        CGImageRelease(image);
        return 4;
    }
    CGContextRef context = CGBitmapContextCreate(pixels, w, h, 8, w * 4, colors,
                                                 (keep_alpha ? kCGImageAlphaPremultipliedLast : kCGImageAlphaNoneSkipLast) | kCGBitmapByteOrder32Big);
    if (context == NULL) {
        CGImageRelease(image);
        return 4;
    }
    CGContextSetBlendMode(context, kCGBlendModeCopy);
    CGContextDrawImage(context, CGRectMake(0, 0, (CGFloat)w, (CGFloat)h), image);
    CGContextRelease(context);
    CGImageRelease(image);
    if (keep_alpha) {
        for (size_t p = 0u; p < need; p += 4u) {
            uint32_t a = pixels[p + 3u];
            if (a == 0u || a == 255u) continue;
            for (size_t c = p; c < p + 3u; c++) {
                uint32_t v = (pixels[c] * 255u + a / 2u) / a;
                pixels[c] = (uint8_t)(v > 255u ? 255u : v);
            }
        }
        return 0;
    }
    size_t i = 0u;
    if (((uintptr_t)pixels & 7u) == 0u) {
        uint64_t *p64 = (uint64_t *)pixels;
        size_t n64 = need >> 3u;
        for (size_t k = 0u; k < n64; k++) {
            p64[k] |= 0xFF000000FF000000ULL;
        }
        i = n64 << 3u;
    }
    for (size_t b = i + 3u; b < need; b += 4u) {
        pixels[b] = 255u;
    }
    return 0;
}

/// Captures the display under the cursor into caller-owned straight RGBA8 (top-down,
/// tightly packed). Returns 0 on success, 1 when Screen Recording permission is missing,
/// 2 on capture failure, 3 when `pixels` is too small (actual dimensions are written to
/// `meta`), and 4 on conversion/buffer failure. `meta` receives width/height as LE u32s
/// at byte offsets 0 and 4 on success and return 3.
static int32_t sg_capture_fullscreen_inner(uint8_t *pixels, size_t pixels_len, uint8_t *meta, size_t meta_len) {
    @autoreleasepool {
        sg_set_meta(meta, meta_len, 0, 0);
        if (pixels == NULL || meta == NULL || meta_len < 8) {
            return 4;
        }
        if (!CGPreflightScreenCaptureAccess()) {
            return 1;
        }
        CGDirectDisplayID did = sg_cursor_display_id();
        NSError *error = nil;
        CGImageRef image = NULL;
        if (@available(macOS 15.2, *)) {
            image = sg_acquire_rect(CGDisplayBounds(did), &error);
        } else {
            image = sg_acquire_display_fallback(&error);
        }
        if (image == NULL) {
            if (sg_is_permission_error(error)) {
                return 1;
            }
            sg_log_capture_error("screen capture", error);
            return 2;
        }
        return sg_emit_captured_image(image, pixels, pixels_len, meta, meta_len, 0u, 0u, NO);
    }
}

static int32_t g_worker_keep_hidden = 0;

int32_t sg_set_worker_keep_hidden(int32_t keep) {
    g_worker_keep_hidden = keep ? 1 : 0;
    return 0;
}

int32_t sg_set_capture_include_parent(int32_t include) {
    g_capture_include_parent = include ? 1 : 0;
    return 0;
}

/// Fullscreen capture entry point. When this process is a GUI capture worker
/// (SCREAMSHOT_GUI_PID set by sg_run_capture_worker), hide the parent GUI application at
/// the window-server level for the duration of the capture and restore it afterwards.
/// Hiding from the external worker process is reliable, unlike in-process window moves.
int32_t sg_capture_fullscreen(uint8_t *pixels, size_t pixels_len, uint8_t *meta, size_t meta_len) {
    @autoreleasepool {
        int parent_pid = 0;
        const char *env = getenv("SCREAMSHOT_GUI_PID");
        if (env != NULL && g_worker_keep_hidden == 0 && getenv("SCREAMSHOT_HIDE_PARENT") != NULL) parent_pid = atoi(env);
        NSRunningApplication *parentApp = nil;
        if (parent_pid > 0) {
            (void)[NSApplication sharedApplication];
            parentApp = [NSRunningApplication runningApplicationWithProcessIdentifier:(pid_t)parent_pid];
            if (parentApp != nil) {
                [parentApp hide];
                usleep(600000);
            }
        }
        int32_t rc = sg_capture_fullscreen_inner(pixels, pixels_len, meta, meta_len);
        if (parentApp != nil) {
            [parentApp unhide];
            [parentApp activateWithOptions:NSApplicationActivateIgnoringOtherApps];
            usleep(120000);
        }
        return rc;
    }
}

/// Pixel dimensions of a rectangular region given in main-display points: width in the
/// high 32 bits, height in the low 32 bits. Used to size the output buffer for --area.
uint64_t sg_region_pixel_size(double x, double y, double w, double h) {
    @autoreleasepool {
        if (x < 0.0 || y < 0.0 || !(w > 0.0) || !(h > 0.0)) return 0u;
        CGDirectDisplayID did = CGMainDisplayID();
        double scale = sg_display_scale(did);
        double pw = ceil(w * scale);
        double ph = ceil(h * scale);
        if (!(pw >= 1.0) || !(ph >= 1.0) || pw > 32768.0 || ph > 32768.0) return 0u;
        return ((uint64_t)((uint32_t)pw) << 32) | (uint64_t)((uint32_t)ph);
    }
}

/// Captures a rectangle in main-display points (top-left origin) and returns pixel dims +
/// pixel origin in meta[0..16]: w, h, px_x, px_y (LE u32). Same return codes as
/// sg_capture_fullscreen. The output is at Retina pixel resolution (2x on this Mac).
int32_t sg_capture_region(double x, double y, double w, double h,
                          uint8_t *pixels, size_t pixels_len, uint8_t *meta, size_t meta_len) {
    @autoreleasepool {
        sg_set_meta(meta, meta_len, 0, 0);
        if (pixels == NULL || meta == NULL || meta_len < 16) return 4;
        if (x < 0.0 || y < 0.0 || !(w > 0.0) || !(h > 0.0)) return 4;
        if (!CGPreflightScreenCaptureAccess()) return 1;
        CGDirectDisplayID did = CGMainDisplayID();
        CGRect bounds = CGDisplayBounds(did);
        double scale = sg_display_scale(did);
        if (x + w > bounds.size.width + 0.001 || y + h > bounds.size.height + 0.001) {
            return 2;
        }
        NSError *error = nil;
        CGImageRef image = NULL;
        if (@available(macOS 15.2, *)) {
            CGRect rect = CGRectMake(bounds.origin.x + x, bounds.origin.y + y, w, h);
            image = sg_acquire_rect(rect, &error);
        } else {
            image = sg_acquire_display_fallback(&error);
        }
        if (image == NULL) {
            if (sg_is_permission_error(error)) return 1;
            sg_log_capture_error("region capture", error);
            return 2;
        }
        uint32_t px_x = (uint32_t)llround(x * scale);
        uint32_t px_y = (uint32_t)llround(y * scale);
        return sg_emit_captured_image(image, pixels, pixels_len, meta, meta_len, px_x, px_y, NO);
    }
}

/// Captures what is on screen right now inside a rectangle given in global display points
/// (top-left origin, any display), snapped to that display's pixel grid. Same return codes
/// and `meta` layout as sg_capture_region; an empty `pixels` reports the size with status 3.
int32_t sg_capture_screen_rect(double x, double y, double w, double h,
                               uint8_t *pixels, size_t pixels_len, uint8_t *meta, size_t meta_len) {
    @autoreleasepool {
        sg_set_meta(meta, meta_len, 0, 0);
        if (meta == NULL || meta_len < 16 || !(w > 0.0) || !(h > 0.0)) return 4;
        if (!CGPreflightScreenCaptureAccess()) return 1;
        CGDirectDisplayID did = CGMainDisplayID();
        CGDirectDisplayID ids[1] = { 0 };
        uint32_t count = 0;
        CGPoint center = CGPointMake(x + w * 0.5, y + h * 0.5);
        if (CGGetDisplaysWithPoint(center, 1, ids, &count) != kCGErrorSuccess || count == 0) return 2;
        did = ids[0];
        CGRect bounds = CGDisplayBounds(did);
        NSError *error = nil;
        CGImageRef full = NULL;
        if (@available(macOS 15.2, *)) {
            full = sg_acquire_rect(bounds, &error);
        } else {
            full = sg_acquire_display_fallback(&error);
        }
        if (full == NULL) {
            if (sg_is_permission_error(error)) return 1;
            sg_log_capture_error("area capture", error);
            return 2;
        }
        double sx = (double)CGImageGetWidth(full) / bounds.size.width;
        double sy = (double)CGImageGetHeight(full) / bounds.size.height;
        CGRect crop = CGRectMake((double)llround((x - bounds.origin.x) * sx), (double)llround((y - bounds.origin.y) * sy),
                                 (double)llround(w * sx), (double)llround(h * sy));
        crop = CGRectIntersection(crop, CGRectMake(0.0, 0.0, (double)CGImageGetWidth(full), (double)CGImageGetHeight(full)));
        if (CGRectIsNull(crop) || crop.size.width < 1.0 || crop.size.height < 1.0) {
            CGImageRelease(full);
            return 2;
        }
        CGImageRef image = CGImageCreateWithImageInRect(full, crop);
        CGImageRelease(full);
        if (image == NULL) return 4;
        return sg_emit_captured_image(image, pixels, pixels_len, meta, meta_len,
                                      (uint32_t)crop.origin.x, (uint32_t)crop.origin.y, NO);
    }
}

static CGImageRef sg_acquire_window(uint32_t window_id, NSError **out_error) {
    if (@available(macOS 15.2, *)) {
        SgShareBox *share = [[SgShareBox alloc] init];
        [SCShareableContent getShareableContentWithCompletionHandler:^(SCShareableContent *content, NSError *error) {
            share.content = content;
            share.error = error;
            dispatch_semaphore_signal(share.sem);
        }];
        long waited = dispatch_semaphore_wait(share.sem, dispatch_time(DISPATCH_TIME_NOW, SG_TIMEOUT_NS));
        if (waited != 0 || share.content == nil) {
            if (out_error != NULL) {
                *out_error = share.error != nil ? share.error : [NSError errorWithDomain:@"Screamshot" code:1001
                                                                               userInfo:@{NSLocalizedDescriptionKey: @"shareable content lookup failed"}];
            }
            return NULL;
        }
        SCWindow *window = nil;
        for (SCWindow *candidate in share.content.windows) {
            if (candidate.windowID == window_id) {
                window = candidate;
                break;
            }
        }
        if (window == nil) {
            if (out_error != NULL) {
                *out_error = [NSError errorWithDomain:@"Screamshot" code:1003
                                             userInfo:@{NSLocalizedDescriptionKey: @"window not found"}];
            }
            return NULL;
        }
        CGRect frame = window.frame;
        CGPoint center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
        SCDisplay *display = nil;
        for (SCDisplay *candidate in share.content.displays) {
            if (CGRectContainsPoint(CGDisplayBounds(candidate.displayID), center)) {
                display = candidate;
                break;
            }
        }
        if (display == nil) {
            for (SCDisplay *candidate in share.content.displays) {
                if (candidate.displayID == CGMainDisplayID()) {
                    display = candidate;
                    break;
                }
            }
        }
        if (display == nil) display = share.content.displays.firstObject;
        double scale_x = 1.0;
        double scale_y = 1.0;
        if (display != nil) {
            uint32_t pw = 0u;
            uint32_t ph = 0u;
            sg_display_pixel_size(display.displayID, &pw, &ph);
            CGRect db = CGDisplayBounds(display.displayID);
            if (db.size.width > 0.0 && pw > 0u) scale_x = (double)pw / (double)db.size.width;
            if (db.size.height > 0.0 && ph > 0u) scale_y = (double)ph / (double)db.size.height;
        } else {
            CGFloat scale = NSScreen.mainScreen != nil ? NSScreen.mainScreen.backingScaleFactor : 1.0;
            scale_x = scale;
            scale_y = scale;
        }
        double pw = frame.size.width * scale_x;
        double ph = frame.size.height * scale_y;
        if (!(pw >= 1.0) || !(ph >= 1.0) || pw > 32768.0 || ph > 32768.0) {
            if (out_error != NULL) {
                *out_error = [NSError errorWithDomain:@"Screamshot" code:1002
                                             userInfo:@{NSLocalizedDescriptionKey: @"window has no capturable size"}];
            }
            return NULL;
        }
        SCContentFilter *filter = [[SCContentFilter alloc] initWithDesktopIndependentWindow:window];
        SCStreamConfiguration *config = [[SCStreamConfiguration alloc] init];
        config.width = (size_t)llround(pw);
        config.height = (size_t)llround(ph);
        config.showsCursor = NO;
        config.capturesAudio = NO;
        config.ignoreShadowsSingleWindow = YES;
        config.colorSpaceName = kCGColorSpaceSRGB;
        SgCaptureBox *box = [[SgCaptureBox alloc] init];
        [SCScreenshotManager captureImageWithFilter:filter
                                      configuration:config
                                   completionHandler:^(CGImageRef image, NSError *error) {
                                       if (image != NULL) box.image = CGImageRetain(image);
                                       box.error = error;
                                       dispatch_semaphore_signal(box.sem);
                                   }];
        waited = dispatch_semaphore_wait(box.sem, dispatch_time(DISPATCH_TIME_NOW, SG_TIMEOUT_NS));
        if (waited != 0 || box.image == NULL) {
            if (out_error != NULL) {
                *out_error = box.error != nil ? box.error : [NSError errorWithDomain:@"Screamshot" code:1001
                                                                           userInfo:@{NSLocalizedDescriptionKey: @"window capture timed out"}];
            }
            return NULL;
        }
        return CGImageRetain(box.image);
    }
    if (out_error != NULL) {
        *out_error = [NSError errorWithDomain:@"Screamshot" code:1000
                                     userInfo:@{NSLocalizedDescriptionKey: @"window capture requires macOS 15.2 or newer"}];
    }
    return NULL;
}

/// Captures one window by its `CGWindowNumber` / `SCWindow.windowID` through a
/// desktop-independent ScreenCaptureKit filter at the window's pixel size (frame × display
/// scale). Overlapping windows and the window shadow are not included, and pixels are
/// straight RGBA so rounded corners stay transparent. Returns 0 on success, 1 when Screen
/// Recording permission is missing, 2 on capture failure or when the window is not found,
/// 3 when `pixels` is too small (window dimensions are written to `meta`), and 4 on
/// conversion/buffer failure. `meta` receives width/height as LE u32s at byte offsets 0/4
/// on success and return 3.
int32_t sg_capture_window(uint32_t window_id, uint8_t *pixels, size_t pixels_len, uint8_t *meta, size_t meta_len) {
    @autoreleasepool {
        sg_set_meta(meta, meta_len, 0, 0);
        if (meta == NULL || meta_len < 8) {
            return 4;
        }
        if (!CGPreflightScreenCaptureAccess()) {
            return 1;
        }
        NSError *error = nil;
        CGImageRef image = sg_acquire_window(window_id, &error);
        if (image == NULL) {
            if (sg_is_permission_error(error)) {
                return 1;
            }
            sg_log_capture_error("window capture", error);
            return 2;
        }
        return sg_emit_captured_image(image, pixels, pixels_len, meta, meta_len, 0u, 0u, YES);
    }
}

#include <stdlib.h>
#include <unistd.h>
#include <sys/wait.h>
#include <spawn.h>
#include <fcntl.h>
#include <sys/stat.h>
extern char **environ;

static char *sg_copy_cstr(const uint8_t *p, size_t n) {
    char *s = (char *)malloc(n + 1u);
    if (s == NULL) return NULL;
    if (n > 0u && p != NULL) memcpy(s, p, n);
    s[n] = '\0';
    return s;
}

/// Copies the running executable to a distinct path
/// (/tmp/screamshot-capture-worker-<uid>-<hash of executable path>) and returns the path
/// bytes (no NUL) into `out`. Two-pass: returns the required length when `out` is too small.
/// Returns -1 on failure.
int64_t sg_prepare_worker(uint8_t *out, size_t out_len) {
    @autoreleasepool {
        char self[4096];
        uint32_t size = (uint32_t)sizeof(self);
        if (_NSGetExecutablePath(self, &size) != 0) return -1;
        char resolved[PATH_MAX];
        if (realpath(self, resolved) == NULL) {
            strncpy(resolved, self, sizeof(resolved) - 1);
            resolved[sizeof(resolved) - 1] = '\0';
        }
        uint64_t path_hash = 1469598103934665603ULL;
        for (const unsigned char *p = (const unsigned char *)resolved; *p != '\0'; ++p) {
            path_hash ^= (uint64_t)*p;
            path_hash *= 1099511628211ULL;
        }
        char worker[PATH_MAX];
        snprintf(worker, sizeof(worker), "/tmp/screamshot-capture-worker-%u-%08llx", (unsigned)getuid(), (unsigned long long)(path_hash & 0xffffffffULL));
        size_t need = strlen(worker);
        if (strcmp(resolved, worker) == 0) {
            if (out == NULL || out_len < need) return (int64_t)need;
            memcpy(out, worker, need);
            return (int64_t)need;
        }
        NSFileManager *fm = [NSFileManager defaultManager];
        if ([fm fileExistsAtPath:[NSString stringWithUTF8String:worker]]) {
            [fm removeItemAtPath:[NSString stringWithUTF8String:worker] error:nil];
        }
        NSError *error = nil;
        if (![fm copyItemAtPath:[NSString stringWithUTF8String:resolved] toPath:[NSString stringWithUTF8String:worker] error:&error]) {
            fprintf(stderr, "screamshot: could not prepare capture worker: %s\n", error.localizedDescription.UTF8String);
            return -1;
        }
        if (chmod(worker, 0755) != 0) return -1;
        if (out == NULL || out_len < need) return (int64_t)need;
        memcpy(out, worker, need);
        return (int64_t)need;
    }
}

/// Spawns `<worker> __capture-worker <mode> <out_path> <x> <y> <w> <h>` and waits.
/// Returns the worker's exit code (0 success, 1 failure, 3 permission denied) or -1 when
/// the worker could not be spawned.
int32_t sg_run_capture_worker(const uint8_t *worker, size_t worker_len,
                              const uint8_t *mode, size_t mode_len,
                              double x, double y, double w, double h,
                              const uint8_t *out_path, size_t out_len) {
    @autoreleasepool {
        char *c_worker = sg_copy_cstr(worker, worker_len);
        char *c_mode = sg_copy_cstr(mode, mode_len);
        char *c_out = sg_copy_cstr(out_path, out_len);
        if (c_worker == NULL || c_mode == NULL || c_out == NULL) {
            free(c_worker); free(c_mode); free(c_out);
            return -1;
        }
        char xs[64], ys[64], ws[64], hs[64];
        snprintf(xs, sizeof(xs), "%.6f", x);
        snprintf(ys, sizeof(ys), "%.6f", y);
        snprintf(ws, sizeof(ws), "%.6f", w);
        snprintf(hs, sizeof(hs), "%.6f", h);
        char *argv[] = { c_worker, "__capture-worker", c_mode, c_out, xs, ys, ws, hs, NULL };
        char parent_pid_buf[32];
        snprintf(parent_pid_buf, sizeof(parent_pid_buf), "%d", (int)getpid());
        setenv("SCREAMSHOT_GUI_PID", parent_pid_buf, 1);
        pid_t pid = 0;
        int rc = posix_spawn(&pid, c_worker, NULL, NULL, argv, environ);
        unsetenv("SCREAMSHOT_GUI_PID");
        free(c_worker); free(c_mode); free(c_out);
        if (rc != 0) {
            fprintf(stderr, "screamshot: capture worker spawn failed: %s\n", strerror(rc));
            return -1;
        }
        int status = 0;
        while (waitpid(pid, &status, 0) < 0) {
            if (errno != EINTR) return -1;
        }
        if (WIFEXITED(status)) return (int32_t)WEXITSTATUS(status);
        if (WIFSIGNALED(status)) return 128 + (int32_t)WTERMSIG(status);
        return -1;
    }
}

#include <sys/mman.h>
#include <signal.h>
#include <errno.h>

static const size_t SG_SHM_CAPACITY = 96u * 1024u * 1024u;

typedef struct {
    uint32_t mode_id;
    uint32_t reserved;
    double x;
    double y;
    double w;
    double h;
} SgWorkerReq;

typedef struct {
    int32_t rc;
    uint32_t w;
    uint32_t h;
    uint32_t px_x;
    uint32_t px_y;
    uint32_t reserved;
} SgWorkerRep;

static int sg_write_exact(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    size_t left = len;
    while (left > 0u) {
        ssize_t n = write(fd, p, left);
        if (n < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (n == 0) return -1;
        p += (size_t)n;
        left -= (size_t)n;
    }
    return 0;
}

static int sg_read_exact(int fd, void *buf, size_t len) {
    uint8_t *p = (uint8_t *)buf;
    size_t left = len;
    while (left > 0u) {
        ssize_t n = read(fd, p, left);
        if (n < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (n == 0) return 1;
        p += (size_t)n;
        left -= (size_t)n;
    }
    return 0;
}

static pid_t g_warm_pid = -1;
static int g_warm_req_fd = -1;
static int g_warm_rep_fd = -1;
static uint8_t *g_warm_shm = NULL;
static size_t g_warm_last_bytes = 0u;
static char g_warm_shm_name[32] = { 0 };
static uint32_t g_warm_seq = 0u;
static int g_warm_atexit_registered = 0;

static void sg_warm_shutdown(void) {
    if (g_warm_req_fd >= 0) { close(g_warm_req_fd); g_warm_req_fd = -1; }
    if (g_warm_rep_fd >= 0) { close(g_warm_rep_fd); g_warm_rep_fd = -1; }
    if (g_warm_pid > 0) {
        int st = 0;
        if (waitpid(g_warm_pid, &st, WNOHANG) == 0) {
            (void)kill(g_warm_pid, SIGTERM);
            (void)waitpid(g_warm_pid, &st, 0);
        }
        g_warm_pid = -1;
    }
    if (g_warm_shm != NULL) {
        munmap(g_warm_shm, SG_SHM_CAPACITY);
        g_warm_shm = NULL;
    }
    if (g_warm_shm_name[0] != '\0') {
        shm_unlink(g_warm_shm_name);
        g_warm_shm_name[0] = '\0';
    }
    g_warm_last_bytes = 0u;
}

static int sg_warm_ensure(const char *worker_path) {
    if (g_warm_pid > 0 && g_warm_req_fd >= 0 && g_warm_rep_fd >= 0 && g_warm_shm != NULL) {
        int st = 0;
        if (waitpid(g_warm_pid, &st, WNOHANG) == 0) {
            return 0;
        }
    }
    sg_warm_shutdown();
    if (!g_warm_atexit_registered) {
        atexit(sg_warm_shutdown);
        g_warm_atexit_registered = 1;
    }
    g_warm_seq += 1u;
    snprintf(g_warm_shm_name, sizeof(g_warm_shm_name), "/sg_%u_%u", (unsigned)getpid(), (unsigned)g_warm_seq);
    shm_unlink(g_warm_shm_name);
    int shm_fd = shm_open(g_warm_shm_name, O_CREAT | O_EXCL | O_RDWR, 0600);
    if (shm_fd < 0) {
        g_warm_shm_name[0] = '\0';
        return -1;
    }
    if (ftruncate(shm_fd, (off_t)SG_SHM_CAPACITY) != 0) {
        close(shm_fd);
        shm_unlink(g_warm_shm_name);
        g_warm_shm_name[0] = '\0';
        return -1;
    }
    void *mapped = mmap(NULL, SG_SHM_CAPACITY, PROT_READ | PROT_WRITE, MAP_SHARED, shm_fd, 0);
    close(shm_fd);
    if (mapped == MAP_FAILED) {
        shm_unlink(g_warm_shm_name);
        g_warm_shm_name[0] = '\0';
        return -1;
    }
    g_warm_shm = (uint8_t *)mapped;

    int req_p[2] = { -1, -1 };
    int rep_p[2] = { -1, -1 };
    if (pipe(req_p) != 0 || pipe(rep_p) != 0) {
        if (req_p[0] >= 0) close(req_p[0]);
        if (req_p[1] >= 0) close(req_p[1]);
        if (rep_p[0] >= 0) close(rep_p[0]);
        if (rep_p[1] >= 0) close(rep_p[1]);
        sg_warm_shutdown();
        return -1;
    }
    (void)fcntl(req_p[1], F_SETFD, FD_CLOEXEC);
    (void)fcntl(rep_p[0], F_SETFD, FD_CLOEXEC);
    (void)fcntl(req_p[1], F_SETNOSIGPIPE, 1);
    char req_fd_s[16], rep_fd_s[16], parent_pid_s[32];
    snprintf(req_fd_s, sizeof(req_fd_s), "%d", req_p[0]);
    snprintf(rep_fd_s, sizeof(rep_fd_s), "%d", rep_p[1]);
    snprintf(parent_pid_s, sizeof(parent_pid_s), "%d", (int)getpid());
    char *argv[] = { (char *)worker_path, "__capture-worker-daemon", req_fd_s, rep_fd_s, g_warm_shm_name, NULL };
    setenv("SCREAMSHOT_GUI_PID", parent_pid_s, 1);
    pid_t pid = 0;
    int rc = posix_spawn(&pid, worker_path, NULL, NULL, argv, environ);
    unsetenv("SCREAMSHOT_GUI_PID");
    close(req_p[0]);
    close(rep_p[1]);
    if (rc != 0) {
        close(req_p[1]);
        close(rep_p[0]);
        sg_warm_shutdown();
        return -1;
    }
    g_warm_pid = pid;
    g_warm_req_fd = req_p[1];
    g_warm_rep_fd = rep_p[0];
    return 0;
}

static uint32_t sg_parse_mode_id(const char *mode) {
    if (strcmp(mode, "fullscreen") == 0) return 1u;
    if (strcmp(mode, "scrollfull") == 0) return 2u;
    if (strcmp(mode, "region") == 0) return 3u;
    if (strcmp(mode, "repeat") == 0) return 4u;
    if (strcmp(mode, "fullscreenall") == 0) return 5u;
    if (strcmp(mode, "area") == 0) return 6u;
    return 0u;
}

/// Runs a capture request against the persistent warm worker over pipe + POSIX shared memory,
/// avoiding process spawn, dyld startup, and /tmp disk I/O. Writes w/h/px_x/px_y into `meta`.
int32_t sg_worker_shm_exec(const uint8_t *worker, size_t worker_len,
                           const uint8_t *mode, size_t mode_len,
                           double x, double y, double w, double h,
                           uint8_t *meta, size_t meta_len) {
    if (worker == NULL || mode == NULL || meta == NULL || meta_len < 16u) return -1;
    char *c_worker = sg_copy_cstr(worker, worker_len);
    char *c_mode = sg_copy_cstr(mode, mode_len);
    if (c_worker == NULL || c_mode == NULL) {
        free(c_worker); free(c_mode);
        return -1;
    }
    uint32_t mode_id = sg_parse_mode_id(c_mode);
    free(c_mode);
    if (mode_id == 0u) {
        free(c_worker);
        return -1;
    }
    SgWorkerReq req = { mode_id, 0u, x, y, w, h };
    SgWorkerRep rep;
    memset(&rep, 0, sizeof(rep));
    int ok = 0;
    for (int attempt = 0; attempt < 2; attempt++) {
        if (sg_warm_ensure(c_worker) != 0) break;
        if (sg_write_exact(g_warm_req_fd, &req, sizeof(req)) == 0 &&
            sg_read_exact(g_warm_rep_fd, &rep, sizeof(rep)) == 0) {
            ok = 1;
            break;
        }
        sg_warm_shutdown();
    }
    free(c_worker);
    if (!ok) return -1;
    if (rep.rc != 0 && rep.rc != 4) sg_warm_shutdown();
    if (rep.rc != 0) return rep.rc;
    size_t need = (size_t)rep.w * (size_t)rep.h * 4u;
    if (rep.w == 0u || rep.h == 0u || need > SG_SHM_CAPACITY) return 1;
    g_warm_last_bytes = need;
    memcpy(meta, &rep.w, 4u);
    memcpy(meta + 4u, &rep.h, 4u);
    memcpy(meta + 8u, &rep.px_x, 4u);
    memcpy(meta + 12u, &rep.px_y, 4u);
    return 0;
}

/// Copies the most recently captured warm-worker frame from POSIX shared memory into `pixels`.
int32_t sg_worker_shm_read(uint8_t *pixels, size_t pixels_len) {
    if (pixels == NULL || g_warm_shm == NULL || g_warm_last_bytes == 0u || pixels_len < g_warm_last_bytes) {
        return 1;
    }
    memcpy(pixels, g_warm_shm, g_warm_last_bytes);
    return 0;
}

static int g_daemon_req_fd = -1;
static int g_daemon_rep_fd = -1;
static uint8_t *g_daemon_shm = NULL;

/// Opens the inherited control pipes and maps the POSIX shared memory inside `__capture-worker-daemon`.
int32_t sg_daemon_open(int32_t req_fd, int32_t rep_fd, const uint8_t *shm_name, size_t shm_len) {
    if (req_fd < 0 || rep_fd < 0 || shm_name == NULL || shm_len == 0u) return -1;
    char *c_name = sg_copy_cstr(shm_name, shm_len);
    if (c_name == NULL) return -1;
    int fd = shm_open(c_name, O_RDWR, 0600);
    if (fd >= 0) {
        shm_unlink(c_name);
    }
    free(c_name);
    if (fd < 0) return -1;
    void *mapped = mmap(NULL, SG_SHM_CAPACITY, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    close(fd);
    if (mapped == MAP_FAILED) return -1;
    g_daemon_req_fd = req_fd;
    g_daemon_rep_fd = rep_fd;
    g_daemon_shm = (uint8_t *)mapped;
    return 0;
}

/// Blocks for the next capture request in `__capture-worker-daemon`. Returns 1 on request, 0 on EOF.
int32_t sg_daemon_recv(uint8_t *req_out, size_t req_len) {
    if (g_daemon_req_fd < 0 || req_out == NULL || req_len < sizeof(SgWorkerReq)) return 0;
    SgWorkerReq req;
    int rc = sg_read_exact(g_daemon_req_fd, &req, sizeof(req));
    if (rc != 0) return 0;
    memcpy(req_out, &req, sizeof(req));
    return 1;
}

static int32_t sg_daemon_send_reply(SgWorkerRep rep) {
    if (g_daemon_rep_fd < 0) return -1;
    return sg_write_exact(g_daemon_rep_fd, &rep, sizeof(rep));
}

/// Sends an error status reply from `__capture-worker-daemon` back to the parent GUI.
int32_t sg_daemon_reply_err(int32_t rc) {
    SgWorkerRep rep = { rc, 0u, 0u, 0u, 0u, 0u };
    return sg_daemon_send_reply(rep);
}

static BOOL sg_pid_has_visible_window(pid_t pid) {
    NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    for (NSDictionary *info in windows) {
        if ([info[(__bridge NSString *)kCGWindowOwnerPID] intValue] == pid &&
            [info[(__bridge NSString *)kCGWindowLayer] intValue] == 0 &&
            [info[(__bridge NSString *)kCGWindowAlpha] doubleValue] > 0.002) return YES;
    }
    return NO;
}

static void sg_wait_for_hidden_parent(void) {
    @autoreleasepool {
        const char *env = getenv("SCREAMSHOT_GUI_PID");
        pid_t parent = env != NULL ? (pid_t)atoi(env) : 0;
        if (parent <= 0 || !sg_pid_has_visible_window(parent)) return;
        for (int i = 0; i < 150 && sg_pid_has_visible_window(parent); i++) usleep(2000);
        usleep(6000);
    }
}

/// Captures directly into mapped shared memory and sends the reply header (zero intermediate copy).
int32_t sg_daemon_capture_reply(uint32_t mode_id, double x, double y, double w, double h,
                                uint32_t crop_x, uint32_t crop_y, uint32_t crop_w, uint32_t crop_h) {
    if (g_daemon_shm == NULL) return sg_daemon_reply_err(1);
    uint8_t meta[16];
    memset(meta, 0, sizeof(meta));
    g_worker_keep_hidden = (mode_id == 2u || mode_id == 5u) ? 1 : 0;
    g_capture_include_parent = (mode_id == 5u) ? 1 : 0;
    int32_t st = 2;
    if (mode_id != 5u && mode_id != 6u) sg_wait_for_hidden_parent();
    if (mode_id == 1u || mode_id == 2u || mode_id == 4u || mode_id == 5u) {
        st = sg_capture_fullscreen(g_daemon_shm, SG_SHM_CAPACITY, meta, sizeof(meta));
    } else if (mode_id == 3u) {
        st = sg_capture_region(x, y, w, h, g_daemon_shm, SG_SHM_CAPACITY, meta, sizeof(meta));
    } else if (mode_id == 6u) {
        st = sg_capture_screen_rect(x, y, w, h, g_daemon_shm, SG_SHM_CAPACITY, meta, sizeof(meta));
    }
    g_capture_include_parent = 0;
    if (st == 1) return sg_daemon_reply_err(3);
    if (st != 0) return sg_daemon_reply_err(1);
    uint32_t gw = 0u, gh = 0u, px_x = 0u, px_y = 0u;
    memcpy(&gw, meta, 4u);
    memcpy(&gh, meta + 4u, 4u);
    memcpy(&px_x, meta + 8u, 4u);
    memcpy(&px_y, meta + 12u, 4u);
    if (mode_id == 4u) {
        if (crop_w == 0u || crop_h == 0u || crop_x + crop_w > gw || crop_y + crop_h > gh) {
            return sg_daemon_reply_err(4);
        }
        size_t src_stride = (size_t)gw * 4u;
        size_t dst_stride = (size_t)crop_w * 4u;
        for (size_t ry = 0u; ry < (size_t)crop_h; ry++) {
            const uint8_t *srow = g_daemon_shm + ((size_t)crop_y + ry) * src_stride + (size_t)crop_x * 4u;
            uint8_t *drow = g_daemon_shm + ry * dst_stride;
            if (drow != srow) memmove(drow, srow, dst_stride);
        }
        gw = crop_w;
        gh = crop_h;
        px_x = crop_x;
        px_y = crop_y;
    }
    SgWorkerRep rep = { 0, gw, gh, px_x, px_y, 0u };
    return sg_daemon_send_reply(rep);
}
