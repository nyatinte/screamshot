// Text glyph rasterization boundary: CoreText draws one line of text into a
// caller-owned premultiplied RGBA8 bitmap. Layout (line splitting, alignment,
// colour/opacity handling, compositing) stays in Blood.
//
// int64_t sg_text_render(const uint8_t *text, size_t len, double font_size, uint32_t rgba,
//                        uint8_t *out, size_t out_len, uint8_t *meta, size_t meta_len)
//   meta[0..4] / meta[4..8] receive w / h as little-endian u32.
//   Returns required pixel byte count (w*h*4). If out is NULL or too small, nothing is
//   written to out but the required count and dimensions are returned. Negative on error.
#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#import <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <math.h>

static void sg_put_u32(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v & 0xffu);
    p[1] = (uint8_t)((v >> 8) & 0xffu);
    p[2] = (uint8_t)((v >> 16) & 0xffu);
    p[3] = (uint8_t)((v >> 24) & 0xffu);
}

int64_t sg_text_render(const uint8_t *text, size_t text_len, double font_size, uint32_t rgba,
                       uint8_t *out, size_t out_len, uint8_t *meta, size_t meta_len) {
    @autoreleasepool {
        if (text == NULL || text_len == 0 || meta == NULL || meta_len < 8) return -1;
        if (!(font_size >= 1.0 && font_size <= 2048.0)) return -1;
        sg_put_u32(meta, 0);
        sg_put_u32(meta + 4, 0);

        NSString *string = [[NSString alloc] initWithBytes:text length:text_len encoding:NSUTF8StringEncoding];
        if (string == nil) return -2;

        CTFontRef font = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, (CGFloat)font_size, NULL);
        if (font == NULL) return -3;
        CGColorSpaceRef colors = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        if (colors == NULL) { CFRelease(font); return -3; }
        CGFloat comps[4] = {
            (CGFloat)((rgba >> 24) & 0xffu) / 255.0,
            (CGFloat)((rgba >> 16) & 0xffu) / 255.0,
            (CGFloat)((rgba >> 8) & 0xffu) / 255.0,
            (CGFloat)(rgba & 0xffu) / 255.0,
        };
        CGColorRef color = CGColorCreate(colors, comps);
        if (color == NULL) { CGColorSpaceRelease(colors); CFRelease(font); return -3; }

        const void *keys[2] = { kCTFontAttributeName, kCTForegroundColorAttributeName };
        const void *vals[2] = { font, color };
        CFDictionaryRef attrs = CFDictionaryCreate(NULL, keys, vals, 2,
                                                   &kCFTypeDictionaryKeyCallBacks,
                                                   &kCFTypeDictionaryValueCallBacks);
        CFAttributedStringRef astr = CFAttributedStringCreate(NULL, (__bridge CFStringRef)string, attrs);
        if (attrs == NULL || astr == NULL) {
            if (attrs != NULL) CFRelease(attrs);
            if (astr != NULL) CFRelease(astr);
            CGColorRelease(color); CGColorSpaceRelease(colors); CFRelease(font);
            return -3;
        }
        CTLineRef line = CTLineCreateWithAttributedString(astr);
        if (line == NULL) {
            CFRelease(astr); CFRelease(attrs); CGColorRelease(color); CGColorSpaceRelease(colors); CFRelease(font);
            return -3;
        }
        CGFloat ascent = 0.0, descent = 0.0, leading = 0.0;
        double width = CTLineGetTypographicBounds(line, &ascent, &descent, &leading);
        if (!(width >= 0.0) || !(ascent >= 0.0) || !(descent >= 0.0)) {
            CFRelease(line); CFRelease(astr); CFRelease(attrs); CGColorRelease(color); CGColorSpaceRelease(colors); CFRelease(font);
            return -3;
        }
        const size_t pad = 2;
        size_t w = (size_t)ceil(width) + 2u * pad;
        size_t h = (size_t)ceil(ascent + descent) + 2u * pad;
        if (w == 0u || h == 0u || w > 16384u || h > 16384u) {
            CFRelease(line); CFRelease(astr); CFRelease(attrs); CGColorRelease(color); CGColorSpaceRelease(colors); CFRelease(font);
            return -3;
        }
        sg_put_u32(meta, (uint32_t)w);
        sg_put_u32(meta + 4, (uint32_t)h);
        size_t need = w * h * 4u;
        if (out == NULL || out_len < need) {
            CFRelease(line); CFRelease(astr); CFRelease(attrs); CGColorRelease(color); CGColorSpaceRelease(colors); CFRelease(font);
            return (int64_t)need;
        }
        memset(out, 0, need);
        CGContextRef ctx = CGBitmapContextCreate(out, w, h, 8, w * 4u, colors,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        if (ctx == NULL) {
            CFRelease(line); CFRelease(astr); CFRelease(attrs); CGColorRelease(color); CGColorSpaceRelease(colors); CFRelease(font);
            return -3;
        }
        CGContextSetShouldAntialias(ctx, true);
        CGContextSetShouldSmoothFonts(ctx, true);
        CGContextSetTextMatrix(ctx, CGAffineTransformIdentity);
        CGContextSetTextPosition(ctx, (CGFloat)pad, (CGFloat)pad + descent);
        CTLineDraw(line, ctx);
        CGContextFlush(ctx);
        CGContextRelease(ctx);
        CFRelease(line); CFRelease(astr); CFRelease(attrs);
        CGColorRelease(color); CGColorSpaceRelease(colors); CFRelease(font);
        return (int64_t)need;
    }
}
