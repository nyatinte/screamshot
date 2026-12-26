// Sanguine OCR / QR boundary (macOS Vision + ImageIO).
//
// ABI: int64_t sg_ocr_image(const uint8_t *data, size_t data_len,
//                           uint8_t *out, size_t out_len)
//
// Input is encoded image file bytes (PNG/JPEG/WebP/HEIC/... through ImageIO).
// Output is compact UTF-8 JSON (NSJSONWritingSortedKeys, no pretty printing):
//   {"lines":["..."],"qr":["payload",...],"text":"line1\nline2"}
// `lines` holds the recognized text in reading order (top-to-bottom, then
// left-to-right for observations sharing a row); `text` joins `lines` with
// "\n"; `qr` holds QR payload strings in reading order (duplicates dropped).
// Returns the required JSON byte count on success. When `out` is NULL or
// `out_len` is smaller than the required count, nothing is written and the
// required count is returned (two-pass sizing). Negative values:
//   -1 invalid arguments, -2 image decode failed, -3 Vision/JSON failed.
// Owned memory is managed with ARC (package.blood passes -fobjc-arc).
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#import <Vision/Vision.h>
#import <CoreVideo/CoreVideo.h>
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <math.h>

// Minimum normalized vertical distance treated as "a different row"; text
// observations whose vertical centers differ by less than this (or by half a
// row height, whichever is larger) are considered on the same visual line.
static const double kSanguineRowTolerance = 0.008;

// Reading order: descending vertical center (Vision's origin is bottom-left,
// so larger y is closer to the top), then ascending x. Each item carries the
// recognized string under @"text" plus normalized geometry (@"x", @"y", @"h").
static NSArray<NSDictionary *> *sg_sort_reading_order(NSArray<NSDictionary *> *items) {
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

// Groups items into visual rows (top-to-bottom), each row sorted left-to-right.
// Items sharing a vertical center within half a row height (or the minimum
// tolerance) belong to the same row.
static NSArray<NSArray<NSDictionary *> *> *sg_row_groups(NSArray<NSDictionary *> *items) {
    NSArray<NSDictionary *> *sorted = sg_sort_reading_order(items);
    NSMutableArray<NSMutableArray<NSDictionary *> *> *groups = [NSMutableArray array];
    NSMutableArray<NSDictionary *> *current = nil;
    double anchor_y = 0.0;
    double row_height = 0.0;
    for (NSDictionary *item in sorted) {
        double y = [item[@"y"] doubleValue];
        double h = [item[@"h"] doubleValue];
        BOOL start_row = (current == nil);
        if (!start_row) {
            double tolerance = fmax(kSanguineRowTolerance, 0.5 * fmax(h, row_height));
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

// Text observations -> reading-order lines (best candidate per observation).
// Observations on the same visual row are joined left-to-right with one space.
static NSArray<NSString *> *sg_text_rows(NSArray<VNRecognizedTextObservation *> *observations) {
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
    for (NSArray<NSDictionary *> *row in sg_row_groups(items)) {
        NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithCapacity:row.count];
        for (NSDictionary *item in row) {
            [parts addObject:item[@"text"]];
        }
        [lines addObject:[parts componentsJoinedByString:@" "]];
    }
    return lines;
}

// Barcode observations -> QR payloads in reading order, first occurrence kept.
static NSArray<NSString *> *sg_qr_payloads(NSArray<VNBarcodeObservation *> *observations) {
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
    for (NSArray<NSDictionary *> *row in sg_row_groups(items)) {
        for (NSDictionary *item in row) {
            [payloads addObject:item[@"text"]];
        }
    }
    return payloads;
}

int64_t sg_ocr_image(const uint8_t *data, size_t data_len, uint8_t *out, size_t out_len) {
    if (data == NULL || data_len == 0) return -1;
    if (out == NULL && out_len > 0) return -1;
    if (data_len > (size_t)INT64_MAX || out_len > (size_t)INT64_MAX) return -1;

    @autoreleasepool {
        // --- Decode the encoded image bytes with ImageIO. ---
        NSData *image_data = [NSData dataWithBytesNoCopy:(void *)data length:data_len freeWhenDone:NO];
        if (image_data == nil) return -2;
        CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)image_data, NULL);
        if (source == NULL) {
            return -2;
        }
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
        if (image == NULL) {
            return -2;
        }

        // --- Recognize text (Japanese + English) and detect QR codes. ---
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
            lines = sg_text_rows(text_results != nil ? text_results : @[]);
            NSArray<VNBarcodeObservation *> *barcode_results = barcode_request.results;
            qr = sg_qr_payloads(barcode_results != nil ? barcode_results : @[]);
        }
        CGImageRelease(image);
        if (!ok) {
            return -3;
        }

        // --- Compact UTF-8 JSON: {"text": "...", "lines": [...], "qr": [...]}. ---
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
        if (json == nil) {
            return -3;
        }
        NSUInteger required = json.length;
        if (required > (NSUInteger)INT64_MAX) {
            return -3;
        }
        // Two-pass buffer sizing: leave `out` untouched unless the whole JSON fits.
        if (out != NULL && out_len >= required) {
            memcpy(out, json.bytes, required);
        }
        return (int64_t)required;
    }
}

// ---- Background cutout (main subject detection) ------------------------------------
//
// ABI: int64_t sg_subject_cutout(const uint8_t *data, size_t data_len,
//                                uint8_t *out, size_t out_len)
//
// Input is encoded image bytes. Uses Vision's foreground instance mask to keep the
// detected subject(s) and make the background transparent, cropped to the union
// bounding box of the subject. Output is a 16-byte LE header [w, h, px_x, px_y]
// (cropped size + origin in input pixels) followed by straight RGBA8 pixels.
// Returns the required byte count (two-pass sizing; nothing written when out is too
// small). Negative codes: -1 invalid args / buffer, -2 image decode failed,
// -3 Vision failed, -4 no subject detected, -5 unsupported macOS.
int64_t sg_subject_cutout(const uint8_t *data, size_t data_len, uint8_t *out, size_t out_len) {
    @autoreleasepool {
        if (data == NULL || data_len == 0u) return -1;
        NSData *ns = [NSData dataWithBytes:data length:data_len];
        CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)ns, NULL);
        if (src == NULL) return -2;
        CGImageRef image = CGImageSourceCreateImageAtIndex(src, 0, NULL);
        CFRelease(src);
        if (image == NULL) return -2;
        size_t W = CGImageGetWidth(image);
        size_t H = CGImageGetHeight(image);
        if (W == 0u || H == 0u || W > 16384u || H > 16384u || H > SIZE_MAX / 4u / W) {
            CGImageRelease(image);
            return -1;
        }
        if (@available(macOS 14.0, *)) {
            VNGenerateForegroundInstanceMaskRequest *request = [[VNGenerateForegroundInstanceMaskRequest alloc] init];
            VNImageRequestHandler *handler = [[VNImageRequestHandler alloc] initWithCGImage:image options:@{}];
            NSError *error = nil;
            if (![handler performRequests:@[request] error:&error]) {
                CGImageRelease(image);
                return -3;
            }
            VNInstanceMaskObservation *observation = request.results.firstObject;
            if (observation == nil || observation.allInstances.count == 0u) {
                CGImageRelease(image);
                return -4;
            }
            CVPixelBufferRef mask = [observation generateScaledMaskForImageForInstances:observation.allInstances
                                                                    fromRequestHandler:handler
                                                                                 error:&error];
            if (mask == NULL) {
                CGImageRelease(image);
                return -3;
            }
            size_t need = W * H * 4u;
            uint8_t *rgba = (uint8_t *)calloc(need, 1u);
            if (rgba == NULL) {
                CVPixelBufferRelease(mask);
                CGImageRelease(image);
                return -1;
            }
            CGColorSpaceRef colors = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
            CGContextRef ctx = (colors != NULL)
                ? CGBitmapContextCreate(rgba, W, H, 8u, W * 4u, colors,
                                        kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big)
                : NULL;
            if (colors != NULL) CGColorSpaceRelease(colors);
            if (ctx == NULL) {
                free(rgba);
                CVPixelBufferRelease(mask);
                CGImageRelease(image);
                return -1;
            }
            CGContextSetBlendMode(ctx, kCGBlendModeCopy);
            CGContextDrawImage(ctx, CGRectMake(0, 0, (CGFloat)W, (CGFloat)H), image);
            CGContextRelease(ctx);
            CGImageRelease(image);

            CVPixelBufferLockBaseAddress(mask, kCVPixelBufferLock_ReadOnly);
            size_t mw = CVPixelBufferGetWidth(mask);
            size_t mh = CVPixelBufferGetHeight(mask);
            size_t mbpr = CVPixelBufferGetBytesPerRow(mask);
            OSType fmt = CVPixelBufferGetPixelFormatType(mask);
            const uint8_t *mbase = (const uint8_t *)CVPixelBufferGetBaseAddress(mask);
            if (mbase == NULL || mw == 0u || mh == 0u) {
                CVPixelBufferUnlockBaseAddress(mask, kCVPixelBufferLock_ReadOnly);
                CVPixelBufferRelease(mask);
                free(rgba);
                return -3;
            }
            size_t min_x = W, min_y = H, max_x = 0u, max_y = 0u;
            bool any = false;
            for (size_t y = 0u; y < H; y++) {
                size_t my = (mh == H) ? y : (y * mh / H);
                if (my >= mh) my = mh - 1u;
                const uint8_t *mrow = mbase + my * mbpr;
                for (size_t x = 0u; x < W; x++) {
                    size_t mx = (mw == W) ? x : (x * mw / W);
                    if (mx >= mw) mx = mw - 1u;
                    float mv = 0.0f;
                    if (fmt == kCVPixelFormatType_OneComponent32Float) {
                        memcpy(&mv, mrow + mx * 4u, sizeof(float));
                    } else if (fmt == kCVPixelFormatType_OneComponent8) {
                        mv = (float)mrow[mx] / 255.0f;
                    } else {
                        // Unknown mask format: report failure rather than corrupt pixels.
                        CVPixelBufferUnlockBaseAddress(mask, kCVPixelBufferLock_ReadOnly);
                        CVPixelBufferRelease(mask);
                        free(rgba);
                        return -3;
                    }
                    if (!(mv > 0.0f)) mv = 0.0f;
                    if (mv > 1.0f) mv = 1.0f;
                    uint32_t a = (uint32_t)lroundf(mv * 255.0f);
                    if (a < 2u) a = 0u;
                    size_t o = (y * W + x) * 4u;
                    rgba[o + 3u] = (uint8_t)a;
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
                free(rgba);
                return -4;
            }
            size_t cw = max_x - min_x + 1u;
            size_t ch = max_y - min_y + 1u;
            if (cw > UINT32_MAX || ch > UINT32_MAX || ch > SIZE_MAX / 4u / cw) {
                free(rgba);
                return -1;
            }
            size_t payload = cw * ch * 4u;
            size_t total = 16u + payload;
            if (total > (size_t)INT64_MAX) {
                free(rgba);
                return -1;
            }
            if (out == NULL || out_len < total) {
                free(rgba);
                return (int64_t)total;
            }
            uint32_t header[4] = { (uint32_t)cw, (uint32_t)ch, (uint32_t)min_x, (uint32_t)min_y };
            memcpy(out, header, 16u);
            uint8_t *dst = out + 16u;
            for (size_t y = 0u; y < ch; y++) {
                for (size_t x = 0u; x < cw; x++) {
                    size_t so = ((min_y + y) * W + (min_x + x)) * 4u;
                    size_t doff = (y * cw + x) * 4u;
                    if (rgba[so + 3u] == 0u) {
                        dst[doff] = 0u; dst[doff + 1u] = 0u; dst[doff + 2u] = 0u; dst[doff + 3u] = 0u;
                    } else {
                        dst[doff] = rgba[so];
                        dst[doff + 1u] = rgba[so + 1u];
                        dst[doff + 2u] = rgba[so + 2u];
                        dst[doff + 3u] = rgba[so + 3u];
                    }
                }
            }
            free(rgba);
            return (int64_t)total;
        }
        CGImageRelease(image);
        return -5;
    }
}
