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

static void sg_log_capture_error(const char *where, NSError *error) {
    if (error == nil) {
        fprintf(stderr, "sanguine: %s failed without an NSError\n", where);
        return;
    }
    fprintf(stderr, "sanguine: %s failed: %s (domain=%s code=%ld)\n", where,
            error.localizedDescription.UTF8String, error.domain.UTF8String, (long)error.code);
}

static CGImageRef sg_acquire_rect(CGRect rect, NSError **out_error) {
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
    CGDirectDisplayID main_id = CGMainDisplayID();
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

/// Pixel width in the high 32 bits, height in the low 32 bits, of the main display's
/// current mode. Used by Blood to size the RGBA output buffer before capturing.
uint64_t sg_fullscreen_pixel_size(void) {
    @autoreleasepool {
        uint32_t w = 0;
        uint32_t h = 0;
        sg_display_pixel_size(CGMainDisplayID(), &w, &h);
        return ((uint64_t)w << 32) | (uint64_t)h;
    }
}

/// Captures the main display into caller-owned straight RGBA8 (top-down, tightly packed).
/// Returns 0 on success, 1 when Screen Recording permission is missing, 2 on capture
/// failure, 3 when `pixels` is too small (actual dimensions are written to `meta`), and
/// 4 on conversion/buffer failure. `meta` receives width and height as little-endian
/// u32s at byte offsets 0 and 4 on success and return 3.
int32_t sg_capture_fullscreen(uint8_t *pixels, size_t pixels_len, uint8_t *meta, size_t meta_len) {
    @autoreleasepool {
        sg_set_meta(meta, meta_len, 0, 0);
        if (pixels == NULL || meta == NULL || meta_len < 8) {
            return 4;
        }
        if (!CGPreflightScreenCaptureAccess()) {
            return 1;
        }
        NSError *error = nil;
        CGImageRef image = NULL;
        if (@available(macOS 15.2, *)) {
            image = sg_acquire_rect(CGDisplayBounds(CGMainDisplayID()), &error);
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
        size_t w = CGImageGetWidth(image);
        size_t h = CGImageGetHeight(image);
        if (w == 0 || h == 0 || w > UINT32_MAX || h > UINT32_MAX) {
            CGImageRelease(image);
            return 2;
        }
        sg_set_meta(meta, meta_len, (uint32_t)w, (uint32_t)h);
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
