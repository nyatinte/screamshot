#include "screamshot_win.h"

typedef enum DWRITE_FACTORY_TYPE {
    DWRITE_FACTORY_TYPE_SHARED = 0,
    DWRITE_FACTORY_TYPE_ISOLATED = 1
} DWRITE_FACTORY_TYPE;

typedef enum DWRITE_FONT_WEIGHT {
    DWRITE_FONT_WEIGHT_THIN = 100,
    DWRITE_FONT_WEIGHT_EXTRA_LIGHT = 200,
    DWRITE_FONT_WEIGHT_LIGHT = 300,
    DWRITE_FONT_WEIGHT_SEMI_LIGHT = 350,
    DWRITE_FONT_WEIGHT_NORMAL = 400,
    DWRITE_FONT_WEIGHT_REGULAR = 400,
    DWRITE_FONT_WEIGHT_MEDIUM = 500,
    DWRITE_FONT_WEIGHT_SEMI_BOLD = 600,
    DWRITE_FONT_WEIGHT_BOLD = 700,
    DWRITE_FONT_WEIGHT_EXTRA_BOLD = 800,
    DWRITE_FONT_WEIGHT_BLACK = 900
} DWRITE_FONT_WEIGHT;

typedef enum DWRITE_FONT_STRETCH {
    DWRITE_FONT_STRETCH_UNDEFINED = 0,
    DWRITE_FONT_STRETCH_ULTRA_CONDENSED = 1,
    DWRITE_FONT_STRETCH_EXTRA_CONDENSED = 2,
    DWRITE_FONT_STRETCH_CONDENSED = 3,
    DWRITE_FONT_STRETCH_SEMI_CONDENSED = 4,
    DWRITE_FONT_STRETCH_NORMAL = 5,
    DWRITE_FONT_STRETCH_SEMI_EXPANDED = 6,
    DWRITE_FONT_STRETCH_EXPANDED = 7,
    DWRITE_FONT_STRETCH_EXTRA_EXPANDED = 8,
    DWRITE_FONT_STRETCH_ULTRA_EXPANDED = 9
} DWRITE_FONT_STRETCH;

typedef enum DWRITE_FONT_STYLE {
    DWRITE_FONT_STYLE_NORMAL = 0,
    DWRITE_FONT_STYLE_OBLIQUE = 1,
    DWRITE_FONT_STYLE_ITALIC = 2
} DWRITE_FONT_STYLE;

typedef enum DWRITE_TEXT_ALIGNMENT {
    DWRITE_TEXT_ALIGNMENT_LEADING = 0,
    DWRITE_TEXT_ALIGNMENT_TRAILING = 1,
    DWRITE_TEXT_ALIGNMENT_CENTER = 2,
    DWRITE_TEXT_ALIGNMENT_JUSTIFIED = 3
} DWRITE_TEXT_ALIGNMENT;

typedef enum DWRITE_PARAGRAPH_ALIGNMENT {
    DWRITE_PARAGRAPH_ALIGNMENT_NEAR = 0,
    DWRITE_PARAGRAPH_ALIGNMENT_CENTER = 1,
    DWRITE_PARAGRAPH_ALIGNMENT_FAR = 2
} DWRITE_PARAGRAPH_ALIGNMENT;

typedef enum DWRITE_WORD_WRAPPING {
    DWRITE_WORD_WRAPPING_WRAP = 0,
    DWRITE_WORD_WRAPPING_NO_WRAP = 1,
    DWRITE_WORD_WRAPPING_EMERGENCY_BREAK = 2,
    DWRITE_WORD_WRAPPING_WHOLE_WORD = 3,
    DWRITE_WORD_WRAPPING_CHARACTER = 4
} DWRITE_WORD_WRAPPING;

typedef enum SCREAM_DWRITE_MEASURING_MODE {
    SCREAM_DWRITE_MEASURING_MODE_NATURAL = 0,
    SCREAM_DWRITE_MEASURING_MODE_GDI_CLASSIC = 1,
    SCREAM_DWRITE_MEASURING_MODE_GDI_NATURAL = 2
} SCREAM_DWRITE_MEASURING_MODE;

typedef enum DWRITE_RENDERING_MODE {
    DWRITE_RENDERING_MODE_DEFAULT = 0,
    DWRITE_RENDERING_MODE_ALIASED = 1,
    DWRITE_RENDERING_MODE_GDI_CLASSIC = 2,
    DWRITE_RENDERING_MODE_GDI_NATURAL = 3,
    DWRITE_RENDERING_MODE_NATURAL = 4,
    DWRITE_RENDERING_MODE_NATURAL_SYMMETRIC = 5,
    DWRITE_RENDERING_MODE_OUTLINE = 6
} DWRITE_RENDERING_MODE;

typedef enum DWRITE_TEXTURE_TYPE {
    DWRITE_TEXTURE_ALIASED_1x1 = 0,
    DWRITE_TEXTURE_CLEARTYPE_3x1 = 1
} DWRITE_TEXTURE_TYPE;

typedef struct DWRITE_MATRIX {
    FLOAT m11;
    FLOAT m12;
    FLOAT m21;
    FLOAT m22;
    FLOAT dx;
    FLOAT dy;
} DWRITE_MATRIX;

typedef struct DWRITE_GLYPH_OFFSET {
    FLOAT advanceOffset;
    FLOAT ascenderOffset;
} DWRITE_GLYPH_OFFSET;

typedef struct DWRITE_TEXT_METRICS {
    FLOAT left;
    FLOAT top;
    FLOAT width;
    FLOAT widthIncludingTrailingWhitespace;
    FLOAT height;
    FLOAT layoutWidth;
    FLOAT layoutHeight;
    UINT32 maxBidiReorderingDepth;
    UINT32 lineCount;
} DWRITE_TEXT_METRICS;

typedef struct DWRITE_OVERHANG_METRICS {
    FLOAT left;
    FLOAT top;
    FLOAT right;
    FLOAT bottom;
} DWRITE_OVERHANG_METRICS;

typedef struct DWRITE_GLYPH_RUN_DESCRIPTION DWRITE_GLYPH_RUN_DESCRIPTION;
typedef struct DWRITE_UNDERLINE DWRITE_UNDERLINE;
typedef struct DWRITE_STRIKETHROUGH DWRITE_STRIKETHROUGH;

typedef struct IDWriteFactory IDWriteFactory;
typedef struct IDWriteTextFormat IDWriteTextFormat;
typedef struct IDWriteTextLayout IDWriteTextLayout;
typedef struct IDWriteTextRenderer IDWriteTextRenderer;
typedef struct IDWriteGlyphRunAnalysis IDWriteGlyphRunAnalysis;
typedef struct IDWriteFontCollection IDWriteFontCollection;
typedef struct IDWriteFontFace IDWriteFontFace;
typedef struct IDWriteInlineObject IDWriteInlineObject;
typedef struct IDWriteRenderingParams IDWriteRenderingParams;

typedef struct DWRITE_GLYPH_RUN {
    IDWriteFontFace *fontFace;
    FLOAT fontEmSize;
    UINT32 glyphCount;
    const UINT16 *glyphIndices;
    const FLOAT *glyphAdvances;
    const DWRITE_GLYPH_OFFSET *glyphOffsets;
    BOOL isSideways;
    UINT32 bidiLevel;
} DWRITE_GLYPH_RUN;

static const GUID SCREAM_IID_IUnknown = {
    0x00000000, 0x0000, 0x0000, { 0xc0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 }
};
static const GUID SCREAM_IID_IDWriteFactory = {
    0xb859ee5a, 0xd838, 0x4b5b, { 0xa2, 0xe8, 0x1a, 0xdc, 0x7d, 0x93, 0xdb, 0x48 }
};
static const GUID SCREAM_IID_IDWritePixelSnapping = {
    0xeaf3a2da, 0xecf4, 0x4d24, { 0xb6, 0x44, 0xb3, 0x4f, 0x68, 0x42, 0x02, 0x4b }
};
static const GUID SCREAM_IID_IDWriteTextRenderer = {
    0xef8a8135, 0x5cc6, 0x45fe, { 0x88, 0x25, 0xc5, 0xa0, 0x72, 0x4e, 0xb8, 0x19 }
};

typedef struct IDWriteFactoryVtbl {
    HRESULT (STDMETHODCALLTYPE *QueryInterface)(IDWriteFactory *This, REFIID riid, void **ppv);
    ULONG (STDMETHODCALLTYPE *AddRef)(IDWriteFactory *This);
    ULONG (STDMETHODCALLTYPE *Release)(IDWriteFactory *This);
    void *reserved_03_14[12];
    HRESULT (STDMETHODCALLTYPE *CreateTextFormat)(IDWriteFactory *This, const WCHAR *fontFamilyName, IDWriteFontCollection *fontCollection, DWRITE_FONT_WEIGHT fontWeight, DWRITE_FONT_STYLE fontStyle, DWRITE_FONT_STRETCH fontStretch, FLOAT fontSize, const WCHAR *localeName, IDWriteTextFormat **textFormat);
    void *reserved_16_17[2];
    HRESULT (STDMETHODCALLTYPE *CreateTextLayout)(IDWriteFactory *This, const WCHAR *string, UINT32 stringLength, IDWriteTextFormat *textFormat, FLOAT maxWidth, FLOAT maxHeight, IDWriteTextLayout **textLayout);
    void *reserved_19_22[4];
    HRESULT (STDMETHODCALLTYPE *CreateGlyphRunAnalysis)(IDWriteFactory *This, const DWRITE_GLYPH_RUN *glyphRun, FLOAT renderingEmSize, const DWRITE_MATRIX *transform, DWRITE_RENDERING_MODE renderingMode, SCREAM_DWRITE_MEASURING_MODE measuringMode, FLOAT baselineOriginX, FLOAT baselineOriginY, IDWriteGlyphRunAnalysis **glyphRunAnalysis);
} IDWriteFactoryVtbl;
struct IDWriteFactory { const IDWriteFactoryVtbl *lpVtbl; };
_Static_assert(offsetof(IDWriteFactoryVtbl, CreateTextFormat) == 15u * sizeof(void *), "IDWriteFactory::CreateTextFormat slot");
_Static_assert(offsetof(IDWriteFactoryVtbl, CreateTextLayout) == 18u * sizeof(void *), "IDWriteFactory::CreateTextLayout slot");
_Static_assert(offsetof(IDWriteFactoryVtbl, CreateGlyphRunAnalysis) == 23u * sizeof(void *), "IDWriteFactory::CreateGlyphRunAnalysis slot");

typedef struct IDWriteTextFormatVtbl {
    HRESULT (STDMETHODCALLTYPE *QueryInterface)(IDWriteTextFormat *This, REFIID riid, void **ppv);
    ULONG (STDMETHODCALLTYPE *AddRef)(IDWriteTextFormat *This);
    ULONG (STDMETHODCALLTYPE *Release)(IDWriteTextFormat *This);
    HRESULT (STDMETHODCALLTYPE *SetTextAlignment)(IDWriteTextFormat *This, DWRITE_TEXT_ALIGNMENT textAlignment);
    HRESULT (STDMETHODCALLTYPE *SetParagraphAlignment)(IDWriteTextFormat *This, DWRITE_PARAGRAPH_ALIGNMENT paragraphAlignment);
    HRESULT (STDMETHODCALLTYPE *SetWordWrapping)(IDWriteTextFormat *This, DWRITE_WORD_WRAPPING wordWrapping);
    void *reserved_06_27[22];
} IDWriteTextFormatVtbl;
struct IDWriteTextFormat { const IDWriteTextFormatVtbl *lpVtbl; };
_Static_assert(offsetof(IDWriteTextFormatVtbl, SetTextAlignment) == 3u * sizeof(void *), "IDWriteTextFormat::SetTextAlignment slot");
_Static_assert(offsetof(IDWriteTextFormatVtbl, SetParagraphAlignment) == 4u * sizeof(void *), "IDWriteTextFormat::SetParagraphAlignment slot");
_Static_assert(offsetof(IDWriteTextFormatVtbl, SetWordWrapping) == 5u * sizeof(void *), "IDWriteTextFormat::SetWordWrapping slot");

typedef struct IDWriteTextLayoutVtbl {
    HRESULT (STDMETHODCALLTYPE *QueryInterface)(IDWriteTextLayout *This, REFIID riid, void **ppv);
    ULONG (STDMETHODCALLTYPE *AddRef)(IDWriteTextLayout *This);
    ULONG (STDMETHODCALLTYPE *Release)(IDWriteTextLayout *This);
    void *reserved_03_27[25];
    void *reserved_28_57[30];
    HRESULT (STDMETHODCALLTYPE *Draw)(IDWriteTextLayout *This, void *clientDrawingContext, IDWriteTextRenderer *renderer, FLOAT originX, FLOAT originY);
    void *reserved_59_GetLineMetrics;
    HRESULT (STDMETHODCALLTYPE *GetMetrics)(IDWriteTextLayout *This, DWRITE_TEXT_METRICS *textMetrics);
    HRESULT (STDMETHODCALLTYPE *GetOverhangMetrics)(IDWriteTextLayout *This, DWRITE_OVERHANG_METRICS *overhangs);
} IDWriteTextLayoutVtbl;
struct IDWriteTextLayout { const IDWriteTextLayoutVtbl *lpVtbl; };
_Static_assert(offsetof(IDWriteTextLayoutVtbl, Draw) == 58u * sizeof(void *), "IDWriteTextLayout::Draw slot");
_Static_assert(offsetof(IDWriteTextLayoutVtbl, GetMetrics) == 60u * sizeof(void *), "IDWriteTextLayout::GetMetrics slot");
_Static_assert(offsetof(IDWriteTextLayoutVtbl, GetOverhangMetrics) == 61u * sizeof(void *), "IDWriteTextLayout::GetOverhangMetrics slot");

typedef struct IDWriteTextRendererVtbl {
    HRESULT (STDMETHODCALLTYPE *QueryInterface)(IDWriteTextRenderer *This, REFIID riid, void **ppv);
    ULONG (STDMETHODCALLTYPE *AddRef)(IDWriteTextRenderer *This);
    ULONG (STDMETHODCALLTYPE *Release)(IDWriteTextRenderer *This);
    HRESULT (STDMETHODCALLTYPE *IsPixelSnappingDisabled)(IDWriteTextRenderer *This, void *clientDrawingContext, BOOL *isDisabled);
    HRESULT (STDMETHODCALLTYPE *GetCurrentTransform)(IDWriteTextRenderer *This, void *clientDrawingContext, DWRITE_MATRIX *transform);
    HRESULT (STDMETHODCALLTYPE *GetPixelsPerDip)(IDWriteTextRenderer *This, void *clientDrawingContext, FLOAT *pixelsPerDip);
    HRESULT (STDMETHODCALLTYPE *DrawGlyphRun)(IDWriteTextRenderer *This, void *clientDrawingContext, FLOAT baselineOriginX, FLOAT baselineOriginY, SCREAM_DWRITE_MEASURING_MODE measuringMode, const DWRITE_GLYPH_RUN *glyphRun, const DWRITE_GLYPH_RUN_DESCRIPTION *glyphRunDescription, IUnknown *clientDrawingEffect);
    HRESULT (STDMETHODCALLTYPE *DrawUnderline)(IDWriteTextRenderer *This, void *clientDrawingContext, FLOAT baselineOriginX, FLOAT baselineOriginY, const DWRITE_UNDERLINE *underline, IUnknown *clientDrawingEffect);
    HRESULT (STDMETHODCALLTYPE *DrawStrikethrough)(IDWriteTextRenderer *This, void *clientDrawingContext, FLOAT baselineOriginX, FLOAT baselineOriginY, const DWRITE_STRIKETHROUGH *strikethrough, IUnknown *clientDrawingEffect);
    HRESULT (STDMETHODCALLTYPE *DrawInlineObject)(IDWriteTextRenderer *This, void *clientDrawingContext, FLOAT baselineOriginX, FLOAT baselineOriginY, IDWriteInlineObject *inlineObject, BOOL isSideways, BOOL isRightToLeft, IUnknown *clientDrawingEffect);
} IDWriteTextRendererVtbl;
struct IDWriteTextRenderer { const IDWriteTextRendererVtbl *lpVtbl; };
_Static_assert(offsetof(IDWriteTextRendererVtbl, IsPixelSnappingDisabled) == 3u * sizeof(void *), "IDWriteTextRenderer::IsPixelSnappingDisabled slot");
_Static_assert(offsetof(IDWriteTextRendererVtbl, DrawGlyphRun) == 6u * sizeof(void *), "IDWriteTextRenderer::DrawGlyphRun slot");
_Static_assert(offsetof(IDWriteTextRendererVtbl, DrawInlineObject) == 9u * sizeof(void *), "IDWriteTextRenderer::DrawInlineObject slot");

typedef struct IDWriteGlyphRunAnalysisVtbl {
    HRESULT (STDMETHODCALLTYPE *QueryInterface)(IDWriteGlyphRunAnalysis *This, REFIID riid, void **ppv);
    ULONG (STDMETHODCALLTYPE *AddRef)(IDWriteGlyphRunAnalysis *This);
    ULONG (STDMETHODCALLTYPE *Release)(IDWriteGlyphRunAnalysis *This);
    HRESULT (STDMETHODCALLTYPE *GetAlphaTextureBounds)(IDWriteGlyphRunAnalysis *This, DWRITE_TEXTURE_TYPE textureType, RECT *textureBounds);
    HRESULT (STDMETHODCALLTYPE *CreateAlphaTexture)(IDWriteGlyphRunAnalysis *This, DWRITE_TEXTURE_TYPE textureType, const RECT *textureBounds, BYTE *alphaValues, UINT32 bufferSize);
    HRESULT (STDMETHODCALLTYPE *GetAlphaBlendParams)(IDWriteGlyphRunAnalysis *This, IDWriteRenderingParams *renderingParams, FLOAT *blendGamma, FLOAT *blendEnhancedContrast, FLOAT *blendClearTypeLevel);
} IDWriteGlyphRunAnalysisVtbl;
struct IDWriteGlyphRunAnalysis { const IDWriteGlyphRunAnalysisVtbl *lpVtbl; };
_Static_assert(offsetof(IDWriteGlyphRunAnalysisVtbl, GetAlphaTextureBounds) == 3u * sizeof(void *), "IDWriteGlyphRunAnalysis::GetAlphaTextureBounds slot");
_Static_assert(offsetof(IDWriteGlyphRunAnalysisVtbl, CreateAlphaTexture) == 4u * sizeof(void *), "IDWriteGlyphRunAnalysis::CreateAlphaTexture slot");
_Static_assert(offsetof(IDWriteGlyphRunAnalysisVtbl, GetAlphaBlendParams) == 5u * sizeof(void *), "IDWriteGlyphRunAnalysis::GetAlphaBlendParams slot");

HRESULT WINAPI DWriteCreateFactory(DWRITE_FACTORY_TYPE factoryType, REFIID iid, IUnknown **factory);

typedef struct {
    IDWriteTextRenderer iface;
    uint8_t *pixels;
    uint32_t width;
    uint32_t height;
    uint32_t rgba;
    IDWriteFactory *factory;
} ScreamTextRenderer;

typedef struct {
    uint8_t *text;
    size_t text_len;
    double font_size;
    uint32_t rgba;
    IDWriteTextLayout *layout;
    uint32_t width;
    uint32_t height;
} ScreamTextCache;

static ScreamTextCache g_text_cache;
static const FLOAT SCREAM_TEXT_PADDING = 2.0f;

static void scream_text_cache_clear(void) {
    if (g_text_cache.layout != NULL) {
        g_text_cache.layout->lpVtbl->Release(g_text_cache.layout);
        g_text_cache.layout = NULL;
    }
    free(g_text_cache.text);
    g_text_cache.text = NULL;
    g_text_cache.text_len = 0u;
    g_text_cache.font_size = 0.0;
    g_text_cache.rgba = 0u;
    g_text_cache.width = 0u;
    g_text_cache.height = 0u;
}

static HRESULT STDMETHODCALLTYPE scream_text_renderer_qi(IDWriteTextRenderer *self, REFIID riid, void **ppv) {
    if (ppv == NULL) {
        return E_POINTER;
    }
    if (IsEqualIID(riid, &SCREAM_IID_IUnknown) || IsEqualIID(riid, &SCREAM_IID_IDWritePixelSnapping) || IsEqualIID(riid, &SCREAM_IID_IDWriteTextRenderer)) {
        *ppv = self;
        self->lpVtbl->AddRef(self);
        return S_OK;
    }
    *ppv = NULL;
    return E_NOINTERFACE;
}

static ULONG STDMETHODCALLTYPE scream_text_renderer_addref(IDWriteTextRenderer *self) {
    (void)self;
    return 1u;
}

static ULONG STDMETHODCALLTYPE scream_text_renderer_release(IDWriteTextRenderer *self) {
    (void)self;
    return 1u;
}

static HRESULT STDMETHODCALLTYPE scream_text_renderer_pixel_snapping_disabled(IDWriteTextRenderer *self, void *context, BOOL *is_disabled) {
    (void)self;
    (void)context;
    if (is_disabled != NULL) {
        *is_disabled = TRUE;
    }
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE scream_text_renderer_current_transform(IDWriteTextRenderer *self, void *context, DWRITE_MATRIX *transform) {
    (void)self;
    (void)context;
    if (transform != NULL) {
        transform->m11 = 1.0f;
        transform->m12 = 0.0f;
        transform->m21 = 0.0f;
        transform->m22 = 1.0f;
        transform->dx = 0.0f;
        transform->dy = 0.0f;
    }
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE scream_text_renderer_pixels_per_dip(IDWriteTextRenderer *self, void *context, FLOAT *pixels_per_dip) {
    (void)self;
    (void)context;
    if (pixels_per_dip != NULL) {
        *pixels_per_dip = 1.0f;
    }
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE scream_text_renderer_draw_glyph_run(IDWriteTextRenderer *self, void *context, FLOAT baseline_origin_x, FLOAT baseline_origin_y, SCREAM_DWRITE_MEASURING_MODE measuring_mode, const DWRITE_GLYPH_RUN *glyph_run, const DWRITE_GLYPH_RUN_DESCRIPTION *glyph_run_description, IUnknown *client_drawing_effect) {
    (void)context;
    (void)measuring_mode;
    (void)glyph_run_description;
    (void)client_drawing_effect;
    ScreamTextRenderer *renderer = (ScreamTextRenderer *)self;
    if (glyph_run == NULL || glyph_run->glyphCount == 0u || renderer->factory == NULL) {
        return S_OK;
    }
    DWRITE_MATRIX transform;
    transform.m11 = 1.0f;
    transform.m12 = 0.0f;
    transform.m21 = 0.0f;
    transform.m22 = 1.0f;
    transform.dx = 0.0f;
    transform.dy = 0.0f;
    IDWriteGlyphRunAnalysis *analysis = NULL;
    HRESULT hr = renderer->factory->lpVtbl->CreateGlyphRunAnalysis(renderer->factory, glyph_run, 1.0f, &transform, DWRITE_RENDERING_MODE_NATURAL, SCREAM_DWRITE_MEASURING_MODE_NATURAL, baseline_origin_x + SCREAM_TEXT_PADDING, baseline_origin_y + SCREAM_TEXT_PADDING, &analysis);
    if (FAILED(hr) || analysis == NULL) {
        return S_OK;
    }
    RECT bounds;
    memset(&bounds, 0, sizeof(bounds));
    hr = analysis->lpVtbl->GetAlphaTextureBounds(analysis, DWRITE_TEXTURE_CLEARTYPE_3x1, &bounds);
    if (FAILED(hr)) {
        analysis->lpVtbl->Release(analysis);
        return S_OK;
    }
    int bw = (int)(bounds.right - bounds.left);
    int bh = (int)(bounds.bottom - bounds.top);
    if (bw <= 0 || bh <= 0) {
        analysis->lpVtbl->Release(analysis);
        return S_OK;
    }
    if ((int64_t)bw * (int64_t)bh > 16 * 1024 * 1024) {
        analysis->lpVtbl->Release(analysis);
        return S_OK;
    }
    size_t alpha_size = (size_t)bw * (size_t)bh * 3u;
    uint8_t *alpha = (uint8_t *)malloc(alpha_size);
    if (alpha == NULL) {
        analysis->lpVtbl->Release(analysis);
        return S_OK;
    }
    hr = analysis->lpVtbl->CreateAlphaTexture(analysis, DWRITE_TEXTURE_CLEARTYPE_3x1, &bounds, alpha, (UINT)alpha_size);
    analysis->lpVtbl->Release(analysis);
    if (FAILED(hr)) {
        free(alpha);
        return S_OK;
    }
    uint32_t color = renderer->rgba;
    uint32_t cr = (color >> 24) & 0xffu;
    uint32_t cg = (color >> 16) & 0xffu;
    uint32_t cb = (color >> 8) & 0xffu;
    uint32_t ca = color & 0xffu;
    int left = (int)bounds.left;
    int top = (int)bounds.top;
    for (int y = 0; y < bh; y++) {
        int py = top + y;
        if (py < 0 || py >= (int)renderer->height) {
            continue;
        }
        const uint8_t *alpha_row = alpha + (size_t)y * (size_t)bw * 3u;
        for (int x = 0; x < bw; x++) {
            const uint8_t *tex = alpha_row + (size_t)x * 3u;
            uint32_t coverage = ((uint32_t)tex[0] + (uint32_t)tex[1] + (uint32_t)tex[2] + 1u) / 3u;
            if (coverage == 0u) {
                continue;
            }
            int px = left + x;
            if (px < 0 || px >= (int)renderer->width) {
                continue;
            }
            uint32_t sa = (ca * coverage + 127u) / 255u;
            uint32_t sr = (cr * sa + 127u) / 255u;
            uint32_t sg = (cg * sa + 127u) / 255u;
            uint32_t sb = (cb * sa + 127u) / 255u;
            uint8_t *dst = renderer->pixels + ((size_t)py * (size_t)renderer->width + (size_t)px) * 4u;
            uint32_t inv = 255u - sa;
            dst[0] = (uint8_t)(sr + (uint32_t)(dst[0] * inv + 127u) / 255u);
            dst[1] = (uint8_t)(sg + (uint32_t)(dst[1] * inv + 127u) / 255u);
            dst[2] = (uint8_t)(sb + (uint32_t)(dst[2] * inv + 127u) / 255u);
            dst[3] = (uint8_t)(sa + (uint32_t)(dst[3] * inv + 127u) / 255u);
        }
    }
    free(alpha);
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE scream_text_renderer_draw_underline(IDWriteTextRenderer *self, void *context, FLOAT baseline_origin_x, FLOAT baseline_origin_y, const DWRITE_UNDERLINE *underline, IUnknown *client_drawing_effect) {
    (void)self;
    (void)context;
    (void)baseline_origin_x;
    (void)baseline_origin_y;
    (void)underline;
    (void)client_drawing_effect;
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE scream_text_renderer_draw_strikethrough(IDWriteTextRenderer *self, void *context, FLOAT baseline_origin_x, FLOAT baseline_origin_y, const DWRITE_STRIKETHROUGH *strikethrough, IUnknown *client_drawing_effect) {
    (void)self;
    (void)context;
    (void)baseline_origin_x;
    (void)baseline_origin_y;
    (void)strikethrough;
    (void)client_drawing_effect;
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE scream_text_renderer_draw_inline_object(IDWriteTextRenderer *self, void *context, FLOAT baseline_origin_x, FLOAT baseline_origin_y, IDWriteInlineObject *inline_object, BOOL is_sideways, BOOL is_right_to_left, IUnknown *client_drawing_effect) {
    (void)self;
    (void)context;
    (void)baseline_origin_x;
    (void)baseline_origin_y;
    (void)inline_object;
    (void)is_sideways;
    (void)is_right_to_left;
    (void)client_drawing_effect;
    return S_OK;
}

static IDWriteTextRendererVtbl g_text_renderer_vtbl = {
    .QueryInterface = scream_text_renderer_qi,
    .AddRef = scream_text_renderer_addref,
    .Release = scream_text_renderer_release,
    .IsPixelSnappingDisabled = scream_text_renderer_pixel_snapping_disabled,
    .GetCurrentTransform = scream_text_renderer_current_transform,
    .GetPixelsPerDip = scream_text_renderer_pixels_per_dip,
    .DrawGlyphRun = scream_text_renderer_draw_glyph_run,
    .DrawUnderline = scream_text_renderer_draw_underline,
    .DrawStrikethrough = scream_text_renderer_draw_strikethrough,
    .DrawInlineObject = scream_text_renderer_draw_inline_object
};

int64_t scream_text_render(const uint8_t *text, size_t text_len, double font_size, uint32_t rgba, uint8_t *out, size_t out_len, uint8_t *meta, size_t meta_len) {
    if (text == NULL || text_len == 0u || meta == NULL || meta_len < 8u) {
        return -1;
    }
    if (!(font_size >= 1.0 && font_size <= 2048.0)) {
        return -1;
    }
    scream_win_store_u32(meta, 0u);
    scream_win_store_u32(meta + 4u, 0u);
    int com = scream_win_com_begin();
    int64_t result = -3;
    IDWriteFactory *factory = NULL;
    HRESULT hr = DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED, &SCREAM_IID_IDWriteFactory, (IUnknown **)&factory);
    if (FAILED(hr) || factory == NULL) {
        scream_win_com_end(com);
        return -3;
    }
    IDWriteTextLayout *layout = NULL;
    uint32_t width = 0u;
    uint32_t height = 0u;
    int cache_hit = 0;
    if (g_text_cache.layout != NULL && g_text_cache.text_len == text_len && g_text_cache.font_size == font_size && g_text_cache.rgba == rgba) {
        if (text_len == 0u || memcmp(g_text_cache.text, text, text_len) == 0) {
            layout = g_text_cache.layout;
            layout->lpVtbl->AddRef(layout);
            width = g_text_cache.width;
            height = g_text_cache.height;
            cache_hit = 1;
        }
    }
    if (!cache_hit) {
        size_t wide_len = 0u;
        wchar_t *wide = scream_win_utf8_to_wide_ex(text, text_len, MB_ERR_INVALID_CHARS, &wide_len);
        if (wide == NULL) {
            result = -2;
            goto cleanup;
        }
        IDWriteTextFormat *format = NULL;
        hr = factory->lpVtbl->CreateTextFormat(factory, L"Segoe UI", NULL, DWRITE_FONT_WEIGHT_NORMAL, DWRITE_FONT_STYLE_NORMAL, DWRITE_FONT_STRETCH_NORMAL, (FLOAT)font_size, L"", &format);
        if (FAILED(hr) || format == NULL) {
            free(wide);
            result = -3;
            goto cleanup;
        }
        format->lpVtbl->SetTextAlignment(format, DWRITE_TEXT_ALIGNMENT_LEADING);
        format->lpVtbl->SetParagraphAlignment(format, DWRITE_PARAGRAPH_ALIGNMENT_NEAR);
        format->lpVtbl->SetWordWrapping(format, DWRITE_WORD_WRAPPING_NO_WRAP);
        hr = factory->lpVtbl->CreateTextLayout(factory, wide, (UINT)wide_len, format, 100000.0f, 100000.0f, &layout);
        format->lpVtbl->Release(format);
        free(wide);
        if (FAILED(hr) || layout == NULL) {
            result = -3;
            goto cleanup;
        }
        DWRITE_TEXT_METRICS metrics;
        memset(&metrics, 0, sizeof(metrics));
        hr = layout->lpVtbl->GetMetrics(layout, &metrics);
        if (FAILED(hr)) {
            layout->lpVtbl->Release(layout);
            layout = NULL;
            result = -3;
            goto cleanup;
        }
        double text_width = (double)metrics.widthIncludingTrailingWhitespace;
        if (text_width < (double)metrics.width) {
            text_width = (double)metrics.width;
        }
        double text_height = (double)metrics.height;
        if (!(text_width >= 0.0) || !(text_height >= 0.0)) {
            layout->lpVtbl->Release(layout);
            layout = NULL;
            result = -3;
            goto cleanup;
        }
        double padded_width = ceil(text_width + (double)SCREAM_TEXT_PADDING * 2.0);
        double padded_height = ceil(text_height + (double)SCREAM_TEXT_PADDING * 2.0);
        if (!(padded_width >= 1.0) || !(padded_height >= 1.0) || padded_width > 16384.0 || padded_height > 16384.0) {
            layout->lpVtbl->Release(layout);
            layout = NULL;
            result = -3;
            goto cleanup;
        }
        width = (uint32_t)padded_width;
        height = (uint32_t)padded_height;
        scream_text_cache_clear();
        uint8_t *copy = (uint8_t *)malloc(text_len);
        if (copy != NULL) {
            memcpy(copy, text, text_len);
            g_text_cache.text = copy;
            g_text_cache.text_len = text_len;
            g_text_cache.font_size = font_size;
            g_text_cache.rgba = rgba;
            g_text_cache.layout = layout;
            layout->lpVtbl->AddRef(layout);
            g_text_cache.width = width;
            g_text_cache.height = height;
        }
    }
    scream_win_store_u32(meta, width);
    scream_win_store_u32(meta + 4u, height);
    size_t need = (size_t)width * (size_t)height * 4u;
    if (out == NULL || out_len < need) {
        result = (int64_t)need;
        goto cleanup;
    }
    memset(out, 0, need);
    ScreamTextRenderer renderer;
    memset(&renderer, 0, sizeof(renderer));
    renderer.iface.lpVtbl = &g_text_renderer_vtbl;
    renderer.pixels = out;
    renderer.width = width;
    renderer.height = height;
    renderer.rgba = rgba;
    renderer.factory = factory;
    hr = layout->lpVtbl->Draw(layout, NULL, (IDWriteTextRenderer *)&renderer, 0.0f, 0.0f);
    if (FAILED(hr)) {
        result = -3;
        goto cleanup;
    }
    result = (int64_t)need;
cleanup:
    if (layout != NULL) {
        layout->lpVtbl->Release(layout);
    }
    if (factory != NULL) {
        factory->lpVtbl->Release(factory);
    }
    scream_win_com_end(com);
    return result;
}
