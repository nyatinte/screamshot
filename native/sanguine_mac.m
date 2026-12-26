// Sanguine macOS OS-boundary helper.
//
// This file is the only place that talks to macOS screen capture and the pasteboard.
// All image encoding (PNG/JPEG/WebP), PPM bridging for pkg/image, file I/O, argument
// parsing and UI state live in Blood. Keeping the boundary here lets the capture and
// clipboard paths be shared verbatim by the CLI and the GUI.
//
// C ABI (declared in core.blood as `extern service SanguineOs`):
//   uint64_t sg_fullscreen_pixel_size(void)
//   int32_t  sg_capture_fullscreen(mut pixels: [u8], mut meta: [u8])
//   int32_t  sg_clipboard_set_png(bytes: [u8])
//
// Known macOS 27 behavior: once a process has captured, another process with the
// same executable path cannot capture until the first process exits. CLI captures
// are therefore short-lived; avoid running the GUI after it has captured while
// invoking the CLI from the same path. See docs/m1-notes.md.
//
// Build: Blood compiles this file via the package's `ffi.macos.c_sources` Link.
// Manual syntax check:
//   clang -fobjc-arc -fsyntax-only -fmodules-cache-path=/tmp/sanguine-modcache \
//         -framework Foundation -framework AppKit -framework ScreenCaptureKit \
//         -framework CoreGraphics native/sanguine_mac.m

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

// Shared state for one asynchronous ScreenCaptureKit call. Heap objects (not __block
// stack slots) keep late callbacks safe if a capture times out and the caller returns.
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

// Pixel dimensions of the main display's current mode (Retina 2x included).
// CGDisplayPixelsWide() reports logical points on scaled Retina displays, so use the
// display mode's pixel width/height and fall back to points * backing scale.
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
        fprintf(stderr, "sanguine: %s failed without an NSError\n", where);
        return;
    }
    fprintf(stderr, "sanguine: %s failed: %s (domain=%s code=%ld)\n", where,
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

// Capture must exclude Sanguine's own UI windows: (1) the GUI worker excludes its parent
// GUI (passed through SANGUINE_GUI_PID), and (2) a CLI process excludes other processes
// running the same executable (e.g. the open GUI). The worker copy has a different path
// from the GUI, so the parent PID env is what identifies the GUI in that case.
static BOOL sg_should_use_filtered_capture(void) {
    // Filtered SCScreenshotManager capture is not used on this macOS: excluding applications
    // captured a black frame and excluding view windows failed/crashed. The GUI hides its
    // windows off-screen for the capture instead and uses the fast SCScreenshotManager path.
    if (getenv("SANGUINE_USE_FILTERED_CAPTURE") != NULL) {
        if (getenv("SANGUINE_GUI_PID") != NULL) return YES;
    }
    return NO;
    if (getenv("SANGUINE_GUI_PID") != NULL) return YES;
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
            *out_error = share.error != nil ? share.error : [NSError errorWithDomain:@"Sanguine" code:1001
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
            *out_error = [NSError errorWithDomain:@"Sanguine" code:1002
                                         userInfo:@{NSLocalizedDescriptionKey: @"no display to capture"}];
        }
        return NULL;
    }
    char self_path[PATH_MAX];
    sg_resolve_self_path(self_path, sizeof(self_path));
    int parent_pid = 0;
    const char *env_pid = getenv("SANGUINE_GUI_PID");
    if (env_pid != NULL) parent_pid = atoi(env_pid);
    NSMutableArray<SCWindow *> *excludedWindows = [NSMutableArray array];
    for (SCWindow *win in share.content.windows) {
        pid_t opid = win.owningApplication != nil ? win.owningApplication.processID : 0;
        if (opid == 0 || opid == getpid()) continue;
        // Only normal content windows; excluding status-item/menu windows can crash SCK.
        if (win.windowLayer != 0) continue;
        if (!win.onScreen) continue;
        BOOL exclude = NO;
        if (parent_pid > 0 && (int)opid == parent_pid) exclude = YES;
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
            *out_error = box.error != nil ? box.error : [NSError errorWithDomain:@"Sanguine" code:1001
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
            *out_error = [NSError errorWithDomain:@"Sanguine" code:1002
                                         userInfo:@{NSLocalizedDescriptionKey: @"capture rect is outside the display"}];
        }
        return NULL;
    }
    if (cx == 0.0 && cy == 0.0 && cw == iw && ch == ih) {
        return full; // already retained by box.image; caller releases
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
            *out_error = [NSError errorWithDomain:@"Sanguine" code:1000
                                         userInfo:@{NSLocalizedDescriptionKey: @"fullscreen capture requires macOS 15.2 or newer"}];
        }
        return NULL;
    }
    long waited = dispatch_semaphore_wait(box.sem, dispatch_time(DISPATCH_TIME_NOW, SG_TIMEOUT_NS));
    if (waited != 0) {
        if (out_error != NULL) {
            *out_error = [NSError errorWithDomain:@"Sanguine" code:1001
                                         userInfo:@{NSLocalizedDescriptionKey: @"screen capture timed out"}];
        }
        return NULL;
    }
    if (box.error != nil && out_error != NULL) {
        *out_error = box.error;
    }
    return box.image != NULL ? CGImageRetain(box.image) : NULL;
}

// Fallback for macOS 15.0/15.1 (ScreenCaptureKit 14 API). The fast path above uses
// SCScreenshotManager's rect API (macOS 15.2+), which avoids enumerating shareable
// content and is fast enough to stay close to Shottr's grab time.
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
            *out_error = [NSError errorWithDomain:@"Sanguine" code:1001
                                         userInfo:@{NSLocalizedDescriptionKey: @"shareable content lookup timed out"}];
        }
        return NULL;
    }
    if (share.content == nil) {
        if (out_error != NULL) {
            *out_error = share.error != nil ? share.error : [NSError errorWithDomain:@"Sanguine" code:1002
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
            *out_error = [NSError errorWithDomain:@"Sanguine" code:1002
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
            *out_error = [NSError errorWithDomain:@"Sanguine" code:1001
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

// Consumes `image` (releases it) and writes straight RGBA8 into caller storage.
// meta[0..4]=w, meta[4..8]=h; when meta_len >= 16 also meta[8..12]=px_x, meta[12..16]=px_y.
static int32_t sg_emit_captured_image(CGImageRef image, uint8_t *pixels, size_t pixels_len,
                                      uint8_t *meta, size_t meta_len, uint32_t px_x, uint32_t px_y) {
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
    CGColorSpaceRef colors = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (colors == NULL) {
        CGImageRelease(image);
        return 4;
    }
    CGContextRef context = CGBitmapContextCreate(pixels, w, h, 8, w * 4, colors,
                                                 kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big);
    if (context == NULL) {
        CGColorSpaceRelease(colors);
        CGImageRelease(image);
        return 4;
    }
    CGContextSetBlendMode(context, kCGBlendModeCopy);
    CGContextDrawImage(context, CGRectMake(0, 0, (CGFloat)w, (CGFloat)h), image);
    CGContextRelease(context);
    CGColorSpaceRelease(colors);
    CGImageRelease(image);
    // The display image is opaque; make the unused X byte explicit straight alpha.
    for (size_t i = 3; i < need; i += 4) {
        pixels[i] = 255;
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
        return sg_emit_captured_image(image, pixels, pixels_len, meta, meta_len, 0u, 0u);
    }
}

static int32_t g_worker_keep_hidden = 0;

int32_t sg_set_worker_keep_hidden(int32_t keep) {
    g_worker_keep_hidden = keep ? 1 : 0;
    return 0;
}

/// Fullscreen capture entry point. When this process is a GUI capture worker
/// (SANGUINE_GUI_PID set by sg_run_capture_worker), hide the parent GUI application at
/// the window-server level for the duration of the capture and restore it afterwards.
/// Hiding from the external worker process is reliable, unlike in-process window moves.
int32_t sg_capture_fullscreen(uint8_t *pixels, size_t pixels_len, uint8_t *meta, size_t meta_len) {
    @autoreleasepool {
        int parent_pid = 0;
        const char *env = getenv("SANGUINE_GUI_PID");
        if (env != NULL && g_worker_keep_hidden == 0 && getenv("SANGUINE_HIDE_PARENT") != NULL) parent_pid = atoi(env);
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
        return sg_emit_captured_image(image, pixels, pixels_len, meta, meta_len, px_x, px_y);
    }
}

/// Replaces the general pasteboard with PNG bytes. Returns 0 on success, 1 on failure.
/// Must be called on the main thread (the GUI's update callback does).
int32_t sg_clipboard_set_png(const uint8_t *png, size_t png_len) {
    @autoreleasepool {
        if (png == NULL || png_len == 0) {
            return 1;
        }
        NSPasteboard *pasteboard = [NSPasteboard generalPasteboard];
        if (pasteboard == nil) {
            return 1;
        }
        [pasteboard clearContents];
        NSData *data = [NSData dataWithBytes:png length:png_len];
        BOOL ok = [pasteboard setData:data forType:NSPasteboardTypePNG];
        if (!ok) {
            fprintf(stderr, "sanguine: NSPasteboard setData for public.png failed\n");
            return 1;
        }
        return 0;
    }
}

// ---- Capture worker process (solves same-executable ScreenCaptureKit exclusion) ------
// The GUI never calls ScreenCaptureKit in its own long-lived process. It copies itself to
// a distinct executable path and spawns that short-lived worker for each capture. The
// worker calls the same Blood capture core; the CLI remains an in-process caller.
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

/// Copies the running executable to a distinct path (/tmp/sanguine-capture-worker-<uid>)
/// and returns the path bytes (no NUL) into `out`. Two-pass: returns the required length
/// when `out` is too small. Returns -1 on failure.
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
        char worker[PATH_MAX];
        snprintf(worker, sizeof(worker), "/tmp/sanguine-capture-worker-%u", (unsigned)getuid());
        size_t need = strlen(worker);
        if (strcmp(resolved, worker) == 0) {
            if (out == NULL || out_len < need) return (int64_t)need;
            memcpy(out, worker, need);
            return (int64_t)need;
        }
        // Always refresh so the worker matches the current binary after rebuilds.
        NSFileManager *fm = [NSFileManager defaultManager];
        if ([fm fileExistsAtPath:[NSString stringWithUTF8String:worker]]) {
            [fm removeItemAtPath:[NSString stringWithUTF8String:worker] error:nil];
        }
        NSError *error = nil;
        if (![fm copyItemAtPath:[NSString stringWithUTF8String:resolved] toPath:[NSString stringWithUTF8String:worker] error:&error]) {
            fprintf(stderr, "sanguine: could not prepare capture worker: %s\n", error.localizedDescription.UTF8String);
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
        setenv("SANGUINE_GUI_PID", parent_pid_buf, 1);
        pid_t pid = 0;
        int rc = posix_spawn(&pid, c_worker, NULL, NULL, argv, environ);
        unsetenv("SANGUINE_GUI_PID");
        free(c_worker); free(c_mode); free(c_out);
        if (rc != 0) {
            fprintf(stderr, "sanguine: capture worker spawn failed: %s\n", strerror(rc));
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

/// Removes a temporary file (best effort). Returns 0.
int32_t sg_remove_file(const uint8_t *path, size_t path_len) {
    char *c_path = sg_copy_cstr(path, path_len);
    if (c_path == NULL) return 1;
    (void)unlink(c_path);
    free(c_path);
    return 0;
}
