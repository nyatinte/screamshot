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

static CGColorSpaceRef sg_text_srgb(void) {
    static CGColorSpaceRef s_cs = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s_cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    });
    return s_cs;
}

static CTFontRef sg_text_cached_font(double font_size) {
    static double s_font_size = -1.0;
    static CTFontRef s_font = NULL;
    if (s_font != NULL && s_font_size == font_size) {
        return s_font;
    }
    CTFontRef next = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, (CGFloat)font_size, NULL);
    if (next == NULL) return NULL;
    if (s_font != NULL) CFRelease(s_font);
    s_font = next;
    s_font_size = font_size;
    return s_font;
}

typedef struct {
    uint8_t *text;
    size_t text_len;
    double font_size;
    uint32_t rgba;
    CTLineRef line;
    size_t w;
    size_t h;
    CGFloat descent;
} SgTextLineCache;

static SgTextLineCache g_line_cache = { NULL, 0u, -1.0, 0u, NULL, 0u, 0u, 0.0 };

static void sg_line_cache_clear(void) {
    if (g_line_cache.line != NULL) {
        CFRelease(g_line_cache.line);
        g_line_cache.line = NULL;
    }
    free(g_line_cache.text);
    g_line_cache.text = NULL;
    g_line_cache.text_len = 0u;
    g_line_cache.font_size = -1.0;
    g_line_cache.rgba = 0u;
    g_line_cache.w = 0u;
    g_line_cache.h = 0u;
    g_line_cache.descent = 0.0;
}

static int sg_line_cache_matches(const uint8_t *text, size_t text_len, double font_size, uint32_t rgba) {
    if (g_line_cache.line == NULL) return 0;
    if (g_line_cache.text_len != text_len) return 0;
    if (g_line_cache.font_size != font_size) return 0;
    if (g_line_cache.rgba != rgba) return 0;
    if (text_len > 0u && memcmp(g_line_cache.text, text, text_len) != 0) return 0;
    return 1;
}

/// Renders one line of UTF-8 text via CoreText into premultiplied RGBA8.
/// Caches the sRGB colorspace, font, and shaped CTLine across the two-pass size-probe
/// and draw sequence so CoreText shapes each line only once.
int64_t sg_text_render(const uint8_t *text, size_t text_len, double font_size, uint32_t rgba,
                       uint8_t *out, size_t out_len, uint8_t *meta, size_t meta_len) {
    @autoreleasepool {
        if (text == NULL || text_len == 0 || meta == NULL || meta_len < 8) return -1;
        if (!(font_size >= 1.0 && font_size <= 2048.0)) return -1;
        sg_put_u32(meta, 0);
        sg_put_u32(meta + 4, 0);

        CGColorSpaceRef colors = sg_text_srgb();
        if (colors == NULL) return -3;

        const size_t pad = 2u;
        CTLineRef line = NULL;
        size_t w = 0u;
        size_t h = 0u;
        CGFloat descent = 0.0;

        if (sg_line_cache_matches(text, text_len, font_size, rgba)) {
            line = g_line_cache.line;
            w = g_line_cache.w;
            h = g_line_cache.h;
            descent = g_line_cache.descent;
        } else {
            sg_line_cache_clear();
            NSString *string = [[NSString alloc] initWithBytes:text length:text_len encoding:NSUTF8StringEncoding];
            if (string == nil) return -2;

            CTFontRef font = sg_text_cached_font(font_size);
            if (font == NULL) return -3;

            CGFloat comps[4] = {
                (CGFloat)((rgba >> 24) & 0xffu) / 255.0,
                (CGFloat)((rgba >> 16) & 0xffu) / 255.0,
                (CGFloat)((rgba >> 8) & 0xffu) / 255.0,
                (CGFloat)(rgba & 0xffu) / 255.0,
            };
            CGColorRef color = CGColorCreate(colors, comps);
            if (color == NULL) return -3;

            const void *keys[2] = { kCTFontAttributeName, kCTForegroundColorAttributeName };
            const void *vals[2] = { font, color };
            CFDictionaryRef attrs = CFDictionaryCreate(NULL, keys, vals, 2,
                                                       &kCFTypeDictionaryKeyCallBacks,
                                                       &kCFTypeDictionaryValueCallBacks);
            CFAttributedStringRef astr = (attrs != NULL)
                ? CFAttributedStringCreate(NULL, (__bridge CFStringRef)string, attrs)
                : NULL;
            if (attrs == NULL || astr == NULL) {
                if (attrs != NULL) CFRelease(attrs);
                if (astr != NULL) CFRelease(astr);
                CGColorRelease(color);
                return -3;
            }
            line = CTLineCreateWithAttributedString(astr);
            CFRelease(astr);
            CFRelease(attrs);
            CGColorRelease(color);
            if (line == NULL) return -3;

            CGFloat ascent = 0.0, leading = 0.0;
            double width = CTLineGetTypographicBounds(line, &ascent, &descent, &leading);
            if (!(width >= 0.0) || !(ascent >= 0.0) || !(descent >= 0.0)) {
                CFRelease(line);
                return -3;
            }
            w = (size_t)ceil(width) + 2u * pad;
            h = (size_t)ceil(ascent + descent) + 2u * pad;
            if (w == 0u || h == 0u || w > 16384u || h > 16384u) {
                CFRelease(line);
                return -3;
            }

            uint8_t *copy = (uint8_t *)malloc(text_len);
            if (copy != NULL) {
                memcpy(copy, text, text_len);
                g_line_cache.text = copy;
                g_line_cache.text_len = text_len;
                g_line_cache.font_size = font_size;
                g_line_cache.rgba = rgba;
                g_line_cache.line = line;
                g_line_cache.w = w;
                g_line_cache.h = h;
                g_line_cache.descent = descent;
            }
        }

        sg_put_u32(meta, (uint32_t)w);
        sg_put_u32(meta + 4, (uint32_t)h);
        size_t need = w * h * 4u;
        if (out == NULL || out_len < need) {
            if (g_line_cache.line != line) CFRelease(line);
            return (int64_t)need;
        }
        memset(out, 0, need);
        CGContextRef ctx = CGBitmapContextCreate(out, w, h, 8, w * 4u, colors,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        if (ctx == NULL) {
            if (g_line_cache.line != line) CFRelease(line);
            return -3;
        }
        CGContextSetShouldAntialias(ctx, true);
        CGContextSetShouldSmoothFonts(ctx, true);
        CGContextSetTextMatrix(ctx, CGAffineTransformIdentity);
        CGContextSetTextPosition(ctx, (CGFloat)pad, (CGFloat)pad + descent);
        CTLineDraw(line, ctx);
        CGContextFlush(ctx);
        CGContextRelease(ctx);
        if (g_line_cache.line != line) CFRelease(line);
        return (int64_t)need;
    }
}
