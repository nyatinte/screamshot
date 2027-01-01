#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#import <Vision/Vision.h>
#import <CoreVideo/CoreVideo.h>
#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

static const double kScreamshotRowTolerance = 0.008;

static CGColorSpaceRef scream_vision_srgb(void) {
    static CGColorSpaceRef s_cs = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s_cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    });
    return s_cs;
}

static uint64_t scream_vision_key(uint64_t tag, const uint8_t *data, size_t len, uint32_t w, uint32_t h) {
    uint64_t key = 0xcbf29ce484222325ULL ^ tag;
    key = (key ^ (uint64_t)len) * 0x100000001b3ULL;
    key = (key ^ ((uint64_t)w << 32 | (uint64_t)h)) * 0x100000001b3ULL;
    if (data != NULL && len > 0u) {
        size_t step = len > 64u ? len / 16u : 1u;
        for (size_t i = 0u; i < len; i += step) {
            key = (key ^ (uint64_t)data[i]) * 0x100000001b3ULL;
        }
        key = (key ^ (uint64_t)data[len - 1u]) * 0x100000001b3ULL;
    }
    return key;
}

typedef struct {
    uint64_t key;
    uint8_t *bytes;
    size_t len;
} ScreamVisionBlobCache;

static ScreamVisionBlobCache g_ocr_cache = { 0u, NULL, 0u };
static ScreamVisionBlobCache g_cutout_cache = { 0u, NULL, 0u };

static void scream_blob_cache_clear(ScreamVisionBlobCache *c) {
    free(c->bytes);
    c->bytes = NULL;
    c->len = 0u;
    c->key = 0u;
}

static void scream_blob_cache_store(ScreamVisionBlobCache *c, uint64_t key, uint8_t *owned_bytes, size_t len) {
    scream_blob_cache_clear(c);
    c->key = key;
    c->bytes = owned_bytes;
    c->len = len;
}

static int64_t scream_blob_cache_try_take(ScreamVisionBlobCache *c, uint64_t key, uint8_t *out, size_t out_len) {
    if (c->bytes == NULL || c->key != key) return -1;
    size_t need = c->len;
    if (out != NULL && out_len >= need) {
        memcpy(out, c->bytes, need);
        scream_blob_cache_clear(c);
    }
    return (int64_t)need;
}

static CGImageRef scream_cgimage_from_rgba(const uint8_t *pixels, size_t pixels_len, uint32_t w, uint32_t h) {
    if (pixels == NULL || w == 0u || h == 0u) return NULL;
    size_t sw = (size_t)w;
    size_t sh = (size_t)h;
    if (sh > SIZE_MAX / 4u / sw) return NULL;
    size_t need = sw * sh * 4u;
    if (pixels_len < need) return NULL;
    CGColorSpaceRef colors = scream_vision_srgb();
    if (colors == NULL) return NULL;
    CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, pixels, need, NULL);
    if (provider == NULL) return NULL;
    CGImageRef img = CGImageCreate(sw, sh, 8u, 32u, sw * 4u, colors,
                                   kCGImageAlphaLast | kCGBitmapByteOrder32Big,
                                   provider, NULL, false, kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    return img;
}

static NSArray<NSDictionary *> *scream_sort_reading_order(NSArray<NSDictionary *> *items) {
    return [items sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        double ay = [a[@"y"] doubleValue];
        double by = [b[@"y"] doubleValue];
        if (fabs(ay - by) > 1e-9) {
            return (ay > by) ? NSOrderedAscending : NSOrderedDescending;
        }
        double ax = [a[@"x"] doubleValue];
        double bx = [b[@"x"] doubleValue];
        if (ax < bx) return NSOrderedAscending;
        if (ax > bx) return NSOrderedDescending;
        return NSOrderedSame;
    }];
}

static NSArray<NSArray<NSDictionary *> *> *scream_row_groups(NSArray<NSDictionary *> *items) {
    NSArray<NSDictionary *> *sorted = scream_sort_reading_order(items);
    NSMutableArray<NSMutableArray<NSDictionary *> *> *groups = [NSMutableArray array];
    NSMutableArray<NSDictionary *> *current = nil;
    double anchor_y = 0.0;
    double row_height = 0.0;
    for (NSDictionary *item in sorted) {
        double y = [item[@"y"] doubleValue];
        double h = [item[@"h"] doubleValue];
        BOOL start_row = (current == nil);
        if (!start_row) {
            double tolerance = fmax(kScreamshotRowTolerance, 0.5 * fmax(h, row_height));
            start_row = (fabs(y - anchor_y) > tolerance);
        }
        if (start_row) {
            current = [NSMutableArray array];
            [groups addObject:current];
            anchor_y = y;
            row_height = h;
        } else if (h > row_height) {
            row_height = h;
        }
        [current addObject:item];
    }
    NSMutableArray<NSArray<NSDictionary *> *> *rows = [NSMutableArray arrayWithCapacity:groups.count];
    for (NSMutableArray<NSDictionary *> *group in groups) {
        [rows addObject:[group sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            double ax = [a[@"x"] doubleValue];
            double bx = [b[@"x"] doubleValue];
            if (ax < bx) return NSOrderedAscending;
            if (ax > bx) return NSOrderedDescending;
            return NSOrderedSame;
        }]];
    }
    return rows;
}

static NSArray<NSString *> *scream_text_rows(NSArray<VNRecognizedTextObservation *> *observations) {
    NSMutableArray<NSDictionary *> *items = [NSMutableArray arrayWithCapacity:observations.count];
    for (VNRecognizedTextObservation *obs in observations) {
        VNRecognizedText *candidate = [obs topCandidates:1].firstObject;
        if (candidate == nil || candidate.string.length == 0) continue;
        CGRect box = obs.boundingBox;
        [items addObject:@{
            @"text": candidate.string,
            @"x": @(CGRectGetMinX(box)),
            @"y": @(CGRectGetMidY(box)),
            @"h": @(CGRectGetHeight(box)),
        }];
    }
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (NSArray<NSDictionary *> *row in scream_row_groups(items)) {
        NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithCapacity:row.count];
        for (NSDictionary *item in row) {
            [parts addObject:item[@"text"]];
        }
        [lines addObject:[parts componentsJoinedByString:@" "]];
    }
    return lines;
}

static NSArray<NSString *> *scream_qr_payloads(NSArray<VNBarcodeObservation *> *observations) {
    NSMutableArray<NSDictionary *> *items = [NSMutableArray arrayWithCapacity:observations.count];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (VNBarcodeObservation *obs in observations) {
        NSString *payload = obs.payloadStringValue;
        if (payload == nil || payload.length == 0) continue;
        if ([seen containsObject:payload]) continue;
        [seen addObject:payload];
        CGRect box = obs.boundingBox;
        [items addObject:@{
            @"text": payload,
            @"x": @(CGRectGetMinX(box)),
            @"y": @(CGRectGetMidY(box)),
            @"h": @(CGRectGetHeight(box)),
        }];
    }
    NSMutableArray<NSString *> *payloads = [NSMutableArray arrayWithCapacity:items.count];
    for (NSArray<NSDictionary *> *row in scream_row_groups(items)) {
        for (NSDictionary *item in row) {
            [payloads addObject:item[@"text"]];
        }
    }
    return payloads;
}

static int64_t scream_ocr_cgimage(CGImageRef image, CGImagePropertyOrientation orientation,
                              uint64_t cache_key, uint8_t *out, size_t out_len) {
    VNRecognizeTextRequest *text_request = [[VNRecognizeTextRequest alloc] init];
    text_request.recognitionLevel = VNRequestTextRecognitionLevelAccurate;
    text_request.recognitionLanguages = @[@"ja-JP", @"en-US"];
    text_request.usesLanguageCorrection = YES;

    VNDetectBarcodesRequest *barcode_request = [[VNDetectBarcodesRequest alloc] init];
    barcode_request.symbologies = @[VNBarcodeSymbologyQR];

    VNImageRequestHandler *handler = [[VNImageRequestHandler alloc] initWithCGImage:image
                                                                          orientation:orientation
                                                                              options:@{}];
    NSError *error = nil;
    BOOL ok = [handler performRequests:@[text_request, barcode_request] error:&error];
    NSArray<NSString *> *lines = @[];
    NSArray<NSString *> *qr = @[];
    if (ok) {
        NSArray<VNRecognizedTextObservation *> *text_results = text_request.results;
        lines = scream_text_rows(text_results != nil ? text_results : @[]);
        NSArray<VNBarcodeObservation *> *barcode_results = barcode_request.results;
        qr = scream_qr_payloads(barcode_results != nil ? barcode_results : @[]);
    }
    if (!ok) return -3;

    NSString *text = [lines componentsJoinedByString:@"\n"];
    NSDictionary *payload = @{
        @"text": text,
        @"lines": lines,
        @"qr": qr,
    };
    NSError *json_error = nil;
    NSData *json = [NSJSONSerialization dataWithJSONObject:payload
                                                   options:(NSJSONWritingSortedKeys |
                                                            NSJSONWritingWithoutEscapingSlashes)
                                                     error:&json_error];
    if (json == nil) return -3;
    NSUInteger required = json.length;
    if (required > (NSUInteger)INT64_MAX) return -3;
    if (out != NULL && out_len >= required) {
        memcpy(out, json.bytes, required);
        scream_blob_cache_clear(&g_ocr_cache);
        return (int64_t)required;
    }
    uint8_t *copy = (uint8_t *)malloc(required > 0u ? required : 1u);
    if (copy != NULL) {
        if (required > 0u) memcpy(copy, json.bytes, required);
        scream_blob_cache_store(&g_ocr_cache, cache_key, copy, required);
    }
    return (int64_t)required;
}

int64_t scream_ocr_image(const uint8_t *data, size_t data_len, uint8_t *out, size_t out_len) {
    if (data == NULL || data_len == 0) return -1;
    if (out == NULL && out_len > 0) return -1;
    if (data_len > (size_t)INT64_MAX || out_len > (size_t)INT64_MAX) return -1;

    uint64_t key = scream_vision_key(0x4f435249ULL, data, data_len, 0u, 0u);
    int64_t cached = scream_blob_cache_try_take(&g_ocr_cache, key, out, out_len);
    if (cached >= 0) return cached;

    @autoreleasepool {
        NSData *image_data = [NSData dataWithBytesNoCopy:(void *)data length:data_len freeWhenDone:NO];
        if (image_data == nil) return -2;
        CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)image_data, NULL);
        if (source == NULL) return -2;
        CGImagePropertyOrientation orientation = kCGImagePropertyOrientationUp;
        CFDictionaryRef properties = CGImageSourceCopyPropertiesAtIndex(source, 0, NULL);
        if (properties != NULL) {
            CFTypeRef value = CFDictionaryGetValue(properties, kCGImagePropertyOrientation);
            if (value != NULL && CFGetTypeID(value) == CFNumberGetTypeID()) {
                int raw = 1;
                if (CFNumberGetValue((CFNumberRef)value, kCFNumberIntType, &raw) && raw >= 1 && raw <= 8) {
                    orientation = (CGImagePropertyOrientation)raw;
                }
            }
            CFRelease(properties);
        }
        CGImageRef image = CGImageSourceCreateImageAtIndex(source, 0, NULL);
        CFRelease(source);
        if (image == NULL) return -2;
        int64_t rc = scream_ocr_cgimage(image, orientation, key, out, out_len);
        CGImageRelease(image);
        return rc;
    }
}

int64_t scream_ocr_rgba(const uint8_t *pixels, size_t pixels_len, uint32_t w, uint32_t h,
                    uint8_t *out, size_t out_len) {
    if (pixels == NULL || pixels_len == 0u || w == 0u || h == 0u) return -1;
    if (out == NULL && out_len > 0u) return -1;
    if (pixels_len > (size_t)INT64_MAX || out_len > (size_t)INT64_MAX) return -1;

    uint64_t key = scream_vision_key(0x4f435252ULL, pixels, pixels_len, w, h);
    int64_t cached = scream_blob_cache_try_take(&g_ocr_cache, key, out, out_len);
    if (cached >= 0) return cached;

    @autoreleasepool {
        CGImageRef image = scream_cgimage_from_rgba(pixels, pixels_len, w, h);
        if (image == NULL) return -2;
        int64_t rc = scream_ocr_cgimage(image, kCGImagePropertyOrientationUp, key, out, out_len);
        CGImageRelease(image);
        return rc;
    }
}

static int64_t scream_cutout_cgimage(CGImageRef image, const uint8_t *raw_rgba, size_t raw_w, size_t raw_h,
                                 uint64_t cache_key, uint8_t *out, size_t out_len) {
    size_t W = CGImageGetWidth(image);
    size_t H = CGImageGetHeight(image);
    if (W == 0u || H == 0u || W > 16384u || H > 16384u || H > SIZE_MAX / 4u / W) {
        return -1;
    }
    if (@available(macOS 14.0, *)) {
        VNGenerateForegroundInstanceMaskRequest *request = [[VNGenerateForegroundInstanceMaskRequest alloc] init];
        VNImageRequestHandler *handler = [[VNImageRequestHandler alloc] initWithCGImage:image options:@{}];
        NSError *error = nil;
        if (![handler performRequests:@[request] error:&error]) {
            return -3;
        }
        VNInstanceMaskObservation *observation = request.results.firstObject;
        if (observation == nil || observation.allInstances.count == 0u) {
            return -4;
        }
        CVPixelBufferRef mask = [observation generateScaledMaskForImageForInstances:observation.allInstances
                                                                fromRequestHandler:handler
                                                                             error:&error];
        if (mask == NULL) {
            return -3;
        }
        size_t need = W * H * 4u;
        uint8_t *owned_rgba = NULL;
        const uint8_t *src_rgb = NULL;
        if (raw_rgba != NULL && raw_w == W && raw_h == H) {
            src_rgb = raw_rgba;
        } else {
            owned_rgba = (uint8_t *)malloc(need);
            if (owned_rgba == NULL) {
                CVPixelBufferRelease(mask);
                return -1;
            }
            CGColorSpaceRef colors = scream_vision_srgb();
            CGContextRef ctx = (colors != NULL)
                ? CGBitmapContextCreate(owned_rgba, W, H, 8u, W * 4u, colors,
                                        kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big)
                : NULL;
            if (ctx == NULL) {
                free(owned_rgba);
                CVPixelBufferRelease(mask);
                return -1;
            }
            CGContextSetBlendMode(ctx, kCGBlendModeCopy);
            CGContextDrawImage(ctx, CGRectMake(0, 0, (CGFloat)W, (CGFloat)H), image);
            CGContextRelease(ctx);
            src_rgb = owned_rgba;
        }

        CVPixelBufferLockBaseAddress(mask, kCVPixelBufferLock_ReadOnly);
        size_t mw = CVPixelBufferGetWidth(mask);
        size_t mh = CVPixelBufferGetHeight(mask);
        size_t mbpr = CVPixelBufferGetBytesPerRow(mask);
        OSType fmt = CVPixelBufferGetPixelFormatType(mask);
        const uint8_t *mbase = (const uint8_t *)CVPixelBufferGetBaseAddress(mask);
        if (mbase == NULL || mw == 0u || mh == 0u ||
            (fmt != kCVPixelFormatType_OneComponent32Float && fmt != kCVPixelFormatType_OneComponent8)) {
            CVPixelBufferUnlockBaseAddress(mask, kCVPixelBufferLock_ReadOnly);
            CVPixelBufferRelease(mask);
            free(owned_rgba);
            return -3;
        }

        uint8_t *alpha_buf = (uint8_t *)malloc(W * H);
        if (alpha_buf == NULL) {
            CVPixelBufferUnlockBaseAddress(mask, kCVPixelBufferLock_ReadOnly);
            CVPixelBufferRelease(mask);
            free(owned_rgba);
            return -1;
        }
        size_t min_x = W, min_y = H, max_x = 0u, max_y = 0u;
        bool any = false;
        for (size_t y = 0u; y < H; y++) {
            size_t my = (mh == H) ? y : (y * mh / H);
            if (my >= mh) my = mh - 1u;
            const uint8_t *mrow = mbase + my * mbpr;
            uint8_t *arow = alpha_buf + y * W;
            for (size_t x = 0u; x < W; x++) {
                size_t mx = (mw == W) ? x : (x * mw / W);
                if (mx >= mw) mx = mw - 1u;
                uint32_t a = 0u;
                if (fmt == kCVPixelFormatType_OneComponent32Float) {
                    float mv = 0.0f;
                    memcpy(&mv, mrow + mx * 4u, sizeof(float));
                    if (mv > 0.0f) {
                        if (mv > 1.0f) mv = 1.0f;
                        a = (uint32_t)(mv * 255.0f + 0.5f);
                    }
                } else {
                    a = (uint32_t)mrow[mx];
                }
                if (a < 2u) a = 0u;
                arow[x] = (uint8_t)a;
                if (a > 0u) {
                    any = true;
                    if (x < min_x) min_x = x;
                    if (x > max_x) max_x = x;
                    if (y < min_y) min_y = y;
                    if (y > max_y) max_y = y;
                }
            }
        }
        CVPixelBufferUnlockBaseAddress(mask, kCVPixelBufferLock_ReadOnly);
        CVPixelBufferRelease(mask);
        if (!any || max_x < min_x || max_y < min_y) {
            free(alpha_buf);
            free(owned_rgba);
            return -4;
        }
        size_t cw = max_x - min_x + 1u;
        size_t ch = max_y - min_y + 1u;
        if (cw > UINT32_MAX || ch > UINT32_MAX || ch > SIZE_MAX / 4u / cw) {
            free(alpha_buf);
            free(owned_rgba);
            return -1;
        }
        size_t payload = cw * ch * 4u;
        size_t total = 16u + payload;
        if (total > (size_t)INT64_MAX) {
            free(alpha_buf);
            free(owned_rgba);
            return -1;
        }
        uint8_t *target = NULL;
        uint8_t *cached_buf = NULL;
        if (out != NULL && out_len >= total) {
            target = out;
        } else {
            cached_buf = (uint8_t *)malloc(total);
            if (cached_buf == NULL) {
                free(alpha_buf);
                free(owned_rgba);
                return -1;
            }
            target = cached_buf;
        }
        uint32_t header[4] = { (uint32_t)cw, (uint32_t)ch, (uint32_t)min_x, (uint32_t)min_y };
        memcpy(target, header, 16u);
        uint8_t *dst = target + 16u;
        size_t row_bytes = cw * 4u;
        for (size_t y = 0u; y < ch; y++) {
            const uint8_t *srow = src_rgb + ((min_y + y) * W + min_x) * 4u;
            uint8_t *drow = dst + y * row_bytes;
            const uint8_t *arow = alpha_buf + (min_y + y) * W + min_x;
            memcpy(drow, srow, row_bytes);
            for (size_t x = 0u; x < cw; x++) {
                drow[x * 4u + 3u] = arow[x];
            }
        }
        free(alpha_buf);
        free(owned_rgba);
        if (cached_buf != NULL) {
            scream_blob_cache_store(&g_cutout_cache, cache_key, cached_buf, total);
        } else {
            scream_blob_cache_clear(&g_cutout_cache);
        }
        return (int64_t)total;
    }
    return -5;
}

int64_t scream_subject_cutout(const uint8_t *data, size_t data_len, uint8_t *out, size_t out_len) {
    @autoreleasepool {
        if (data == NULL || data_len == 0u) return -1;
        uint64_t key = scream_vision_key(0x43555449ULL, data, data_len, 0u, 0u);
        int64_t cached = scream_blob_cache_try_take(&g_cutout_cache, key, out, out_len);
        if (cached >= 0) return cached;

        NSData *ns = [NSData dataWithBytesNoCopy:(void *)data length:data_len freeWhenDone:NO];
        if (ns == nil) return -2;
        CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)ns, NULL);
        if (src == NULL) return -2;
        CGImageRef image = CGImageSourceCreateImageAtIndex(src, 0, NULL);
        CFRelease(src);
        if (image == NULL) return -2;
        int64_t rc = scream_cutout_cgimage(image, NULL, 0u, 0u, key, out, out_len);
        CGImageRelease(image);
        return rc;
    }
}

int64_t scream_subject_cutout_rgba(const uint8_t *pixels, size_t pixels_len, uint32_t w, uint32_t h,
                               uint8_t *out, size_t out_len) {
    @autoreleasepool {
        if (pixels == NULL || pixels_len == 0u || w == 0u || h == 0u) return -1;
        uint64_t key = scream_vision_key(0x43555452ULL, pixels, pixels_len, w, h);
        int64_t cached = scream_blob_cache_try_take(&g_cutout_cache, key, out, out_len);
        if (cached >= 0) return cached;

        CGImageRef image = scream_cgimage_from_rgba(pixels, pixels_len, w, h);
        if (image == NULL) return -2;
        int64_t rc = scream_cutout_cgimage(image, pixels, (size_t)w, (size_t)h, key, out, out_len);
        CGImageRelease(image);
        return rc;
    }
}

extern int64_t scream_iterseg_box_mask_rgba(
    const uint8_t *pixels, size_t pixels_len, uint32_t w, uint32_t h,
    double bx0, double by0, double bx1, double by1,
    uint8_t *out_alpha, size_t out_len);
extern int64_t scream_iterseg_auto_mask_rgba(
    const uint8_t *pixels, size_t pixels_len, uint32_t w, uint32_t h,
    uint8_t *out_alpha, size_t out_len);

int64_t scream_box_cutout_mask_rgba(
    const uint8_t *pixels, size_t pixels_len, uint32_t w, uint32_t h,
    double bx0, double by0, double bx1, double by1,
    uint8_t *out_alpha, size_t out_len) {
    @autoreleasepool {
        return scream_iterseg_box_mask_rgba(pixels, pixels_len, w, h, bx0, by0, bx1, by1, out_alpha, out_len);
    }
}

int64_t scream_auto_iterseg_mask_rgba(
    const uint8_t *pixels, size_t pixels_len, uint32_t w, uint32_t h,
    uint8_t *out_alpha, size_t out_len) {
    @autoreleasepool {
        return scream_iterseg_auto_mask_rgba(pixels, pixels_len, w, h, out_alpha, out_len);
    }
}
