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
