#include "screamshot_win.h"

typedef struct ScreamWinRtUnknownVtbl {
    HRESULT (STDMETHODCALLTYPE *QueryInterface)(void *This, REFIID riid, void **ppv);
    ULONG (STDMETHODCALLTYPE *AddRef)(void *This);
    ULONG (STDMETHODCALLTYPE *Release)(void *This);
} ScreamWinRtUnknownVtbl;

typedef struct ScreamClosableVtbl {
    HRESULT (STDMETHODCALLTYPE *QueryInterface)(void *This, REFIID riid, void **ppv);
    ULONG (STDMETHODCALLTYPE *AddRef)(void *This);
    ULONG (STDMETHODCALLTYPE *Release)(void *This);
    void *reserved_03_05[3];
    HRESULT (STDMETHODCALLTYPE *Close)(void *This);
} ScreamClosableVtbl;
_Static_assert(offsetof(ScreamClosableVtbl, Close) == 6u * sizeof(void *), "IClosable::Close slot");

typedef struct ScreamMemoryBufferVtbl {
    HRESULT (STDMETHODCALLTYPE *QueryInterface)(void *This, REFIID riid, void **ppv);
    ULONG (STDMETHODCALLTYPE *AddRef)(void *This);
    ULONG (STDMETHODCALLTYPE *Release)(void *This);
    void *reserved_03_05[3];
    HRESULT (STDMETHODCALLTYPE *CreateReference)(void *This, void **reference);
} ScreamMemoryBufferVtbl;
_Static_assert(offsetof(ScreamMemoryBufferVtbl, CreateReference) == 6u * sizeof(void *), "IMemoryBuffer::CreateReference slot");

typedef struct ScreamMemoryBufferByteAccessVtbl {
    HRESULT (STDMETHODCALLTYPE *QueryInterface)(void *This, REFIID riid, void **ppv);
    ULONG (STDMETHODCALLTYPE *AddRef)(void *This);
    ULONG (STDMETHODCALLTYPE *Release)(void *This);
    HRESULT (STDMETHODCALLTYPE *GetBuffer)(void *This, uint8_t **value, uint32_t *capacity);
} ScreamMemoryBufferByteAccessVtbl;
_Static_assert(offsetof(ScreamMemoryBufferByteAccessVtbl, GetBuffer) == 3u * sizeof(void *), "IMemoryBufferByteAccess::GetBuffer slot");

typedef struct ScreamSoftwareBitmapFactoryVtbl {
    HRESULT (STDMETHODCALLTYPE *QueryInterface)(void *This, REFIID riid, void **ppv);
    ULONG (STDMETHODCALLTYPE *AddRef)(void *This);
    ULONG (STDMETHODCALLTYPE *Release)(void *This);
    void *reserved_03_05[3];
    HRESULT (STDMETHODCALLTYPE *Create)(void *This, int32_t format, int32_t width, int32_t height, void **bitmap);
    HRESULT (STDMETHODCALLTYPE *CreateWithAlpha)(void *This, int32_t format, int32_t width, int32_t height, int32_t alpha, void **bitmap);
} ScreamSoftwareBitmapFactoryVtbl;
_Static_assert(offsetof(ScreamSoftwareBitmapFactoryVtbl, Create) == 6u * sizeof(void *), "ISoftwareBitmapFactory::Create slot");
_Static_assert(offsetof(ScreamSoftwareBitmapFactoryVtbl, CreateWithAlpha) == 7u * sizeof(void *), "ISoftwareBitmapFactory::CreateWithAlpha slot");

typedef struct ScreamSoftwareBitmapVtbl {
    HRESULT (STDMETHODCALLTYPE *QueryInterface)(void *This, REFIID riid, void **ppv);
    ULONG (STDMETHODCALLTYPE *AddRef)(void *This);
    ULONG (STDMETHODCALLTYPE *Release)(void *This);
    void *reserved_03_05[3];
    HRESULT (STDMETHODCALLTYPE *get_BitmapPixelFormat)(void *This, int32_t *value);
    HRESULT (STDMETHODCALLTYPE *get_BitmapAlphaMode)(void *This, int32_t *value);
    HRESULT (STDMETHODCALLTYPE *get_PixelWidth)(void *This, int32_t *value);
    HRESULT (STDMETHODCALLTYPE *get_PixelHeight)(void *This, int32_t *value);
    HRESULT (STDMETHODCALLTYPE *get_IsReadOnly)(void *This, uint8_t *value);
    HRESULT (STDMETHODCALLTYPE *put_DpiX)(void *This, double value);
    HRESULT (STDMETHODCALLTYPE *get_DpiX)(void *This, double *value);
    HRESULT (STDMETHODCALLTYPE *put_DpiY)(void *This, double value);
    HRESULT (STDMETHODCALLTYPE *get_DpiY)(void *This, double *value);
    HRESULT (STDMETHODCALLTYPE *LockBuffer)(void *This, int32_t mode, void **buffer);
} ScreamSoftwareBitmapVtbl;
_Static_assert(offsetof(ScreamSoftwareBitmapVtbl, LockBuffer) == 15u * sizeof(void *), "ISoftwareBitmap::LockBuffer slot");

typedef struct ScreamBitmapPlaneDescription {
    int32_t start_index;
    int32_t width;
    int32_t height;
    int32_t stride;
} ScreamBitmapPlaneDescription;

typedef struct ScreamBitmapBufferVtbl {
    HRESULT (STDMETHODCALLTYPE *QueryInterface)(void *This, REFIID riid, void **ppv);
    ULONG (STDMETHODCALLTYPE *AddRef)(void *This);
    ULONG (STDMETHODCALLTYPE *Release)(void *This);
    void *reserved_03_05[3];
    HRESULT (STDMETHODCALLTYPE *GetPlaneCount)(void *This, int32_t *value);
    HRESULT (STDMETHODCALLTYPE *GetPlaneDescription)(void *This, int32_t index, ScreamBitmapPlaneDescription *description);
} ScreamBitmapBufferVtbl;
_Static_assert(offsetof(ScreamBitmapBufferVtbl, GetPlaneCount) == 6u * sizeof(void *), "IBitmapBuffer::GetPlaneCount slot");
_Static_assert(offsetof(ScreamBitmapBufferVtbl, GetPlaneDescription) == 7u * sizeof(void *), "IBitmapBuffer::GetPlaneDescription slot");

typedef struct ScreamOcrEngineStaticsVtbl {
    HRESULT (STDMETHODCALLTYPE *QueryInterface)(void *This, REFIID riid, void **ppv);
    ULONG (STDMETHODCALLTYPE *AddRef)(void *This);
    ULONG (STDMETHODCALLTYPE *Release)(void *This);
    void *reserved_03_05[3];
    HRESULT (STDMETHODCALLTYPE *get_MaxImageDimension)(void *This, uint32_t *value);
    HRESULT (STDMETHODCALLTYPE *get_AvailableRecognizerLanguages)(void *This, void **value);
    HRESULT (STDMETHODCALLTYPE *IsLanguageSupported)(void *This, void *language, uint8_t *result);
    HRESULT (STDMETHODCALLTYPE *TryCreateFromLanguage)(void *This, void *language, void **engine);
    HRESULT (STDMETHODCALLTYPE *TryCreateFromUserProfileLanguages)(void *This, void **engine);
} ScreamOcrEngineStaticsVtbl;
_Static_assert(offsetof(ScreamOcrEngineStaticsVtbl, get_MaxImageDimension) == 6u * sizeof(void *), "IOcrEngineStatics::get_MaxImageDimension slot");
_Static_assert(offsetof(ScreamOcrEngineStaticsVtbl, get_AvailableRecognizerLanguages) == 7u * sizeof(void *), "IOcrEngineStatics::get_AvailableRecognizerLanguages slot");
_Static_assert(offsetof(ScreamOcrEngineStaticsVtbl, IsLanguageSupported) == 8u * sizeof(void *), "IOcrEngineStatics::IsLanguageSupported slot");
_Static_assert(offsetof(ScreamOcrEngineStaticsVtbl, TryCreateFromLanguage) == 9u * sizeof(void *), "IOcrEngineStatics::TryCreateFromLanguage slot");
_Static_assert(offsetof(ScreamOcrEngineStaticsVtbl, TryCreateFromUserProfileLanguages) == 10u * sizeof(void *), "IOcrEngineStatics::TryCreateFromUserProfileLanguages slot");

typedef struct ScreamOcrEngineVtbl {
    HRESULT (STDMETHODCALLTYPE *QueryInterface)(void *This, REFIID riid, void **ppv);
    ULONG (STDMETHODCALLTYPE *AddRef)(void *This);
    ULONG (STDMETHODCALLTYPE *Release)(void *This);
    void *reserved_03_05[3];
    HRESULT (STDMETHODCALLTYPE *RecognizeAsync)(void *This, void *bitmap, void **operation);
    HRESULT (STDMETHODCALLTYPE *get_RecognizerLanguage)(void *This, void **language);
} ScreamOcrEngineVtbl;
_Static_assert(offsetof(ScreamOcrEngineVtbl, RecognizeAsync) == 6u * sizeof(void *), "IOcrEngine::RecognizeAsync slot");
_Static_assert(offsetof(ScreamOcrEngineVtbl, get_RecognizerLanguage) == 7u * sizeof(void *), "IOcrEngine::get_RecognizerLanguage slot");

typedef struct ScreamOcrResultVtbl {
    HRESULT (STDMETHODCALLTYPE *QueryInterface)(void *This, REFIID riid, void **ppv);
    ULONG (STDMETHODCALLTYPE *AddRef)(void *This);
    ULONG (STDMETHODCALLTYPE *Release)(void *This);
    void *reserved_03_05[3];
    HRESULT (STDMETHODCALLTYPE *get_Lines)(void *This, void **lines);
    HRESULT (STDMETHODCALLTYPE *get_TextAngle)(void *This, void **angle);
    HRESULT (STDMETHODCALLTYPE *get_Text)(void *This, void **text);
} ScreamOcrResultVtbl;
_Static_assert(offsetof(ScreamOcrResultVtbl, get_Lines) == 6u * sizeof(void *), "IOcrResult::get_Lines slot");
_Static_assert(offsetof(ScreamOcrResultVtbl, get_TextAngle) == 7u * sizeof(void *), "IOcrResult::get_TextAngle slot");
_Static_assert(offsetof(ScreamOcrResultVtbl, get_Text) == 8u * sizeof(void *), "IOcrResult::get_Text slot");

typedef struct ScreamOcrLineVtbl {
    HRESULT (STDMETHODCALLTYPE *QueryInterface)(void *This, REFIID riid, void **ppv);
    ULONG (STDMETHODCALLTYPE *AddRef)(void *This);
    ULONG (STDMETHODCALLTYPE *Release)(void *This);
    void *reserved_03_05[3];
    HRESULT (STDMETHODCALLTYPE *get_Words)(void *This, void **words);
    HRESULT (STDMETHODCALLTYPE *get_Text)(void *This, void **text);
} ScreamOcrLineVtbl;
_Static_assert(offsetof(ScreamOcrLineVtbl, get_Words) == 6u * sizeof(void *), "IOcrLine::get_Words slot");
_Static_assert(offsetof(ScreamOcrLineVtbl, get_Text) == 7u * sizeof(void *), "IOcrLine::get_Text slot");

typedef struct ScreamVectorViewVtbl {
    HRESULT (STDMETHODCALLTYPE *QueryInterface)(void *This, REFIID riid, void **ppv);
    ULONG (STDMETHODCALLTYPE *AddRef)(void *This);
    ULONG (STDMETHODCALLTYPE *Release)(void *This);
    void *reserved_03_05[3];
    HRESULT (STDMETHODCALLTYPE *GetAt)(void *This, uint32_t index, void **value);
    HRESULT (STDMETHODCALLTYPE *get_Size)(void *This, uint32_t *size);
} ScreamVectorViewVtbl;
_Static_assert(offsetof(ScreamVectorViewVtbl, GetAt) == 6u * sizeof(void *), "IVectorView::GetAt slot");
_Static_assert(offsetof(ScreamVectorViewVtbl, get_Size) == 7u * sizeof(void *), "IVectorView::get_Size slot");

typedef struct ScreamAsyncInfoVtbl {
    HRESULT (STDMETHODCALLTYPE *QueryInterface)(void *This, REFIID riid, void **ppv);
    ULONG (STDMETHODCALLTYPE *AddRef)(void *This);
    ULONG (STDMETHODCALLTYPE *Release)(void *This);
    void *reserved_03_05[3];
    HRESULT (STDMETHODCALLTYPE *get_Id)(void *This, uint32_t *value);
    HRESULT (STDMETHODCALLTYPE *get_Status)(void *This, int32_t *value);
    HRESULT (STDMETHODCALLTYPE *get_ErrorCode)(void *This, HRESULT *value);
    HRESULT (STDMETHODCALLTYPE *Cancel)(void *This);
    HRESULT (STDMETHODCALLTYPE *Close)(void *This);
} ScreamAsyncInfoVtbl;
_Static_assert(offsetof(ScreamAsyncInfoVtbl, get_Id) == 6u * sizeof(void *), "IAsyncInfo::get_Id slot");
_Static_assert(offsetof(ScreamAsyncInfoVtbl, get_Status) == 7u * sizeof(void *), "IAsyncInfo::get_Status slot");
_Static_assert(offsetof(ScreamAsyncInfoVtbl, get_ErrorCode) == 8u * sizeof(void *), "IAsyncInfo::get_ErrorCode slot");
_Static_assert(offsetof(ScreamAsyncInfoVtbl, Cancel) == 9u * sizeof(void *), "IAsyncInfo::Cancel slot");
_Static_assert(offsetof(ScreamAsyncInfoVtbl, Close) == 10u * sizeof(void *), "IAsyncInfo::Close slot");

typedef struct ScreamAsyncOperationVtbl {
    HRESULT (STDMETHODCALLTYPE *QueryInterface)(void *This, REFIID riid, void **ppv);
    ULONG (STDMETHODCALLTYPE *AddRef)(void *This);
    ULONG (STDMETHODCALLTYPE *Release)(void *This);
    void *reserved_03_05[3];
    HRESULT (STDMETHODCALLTYPE *put_Completed)(void *This, void *handler);
    HRESULT (STDMETHODCALLTYPE *get_Completed)(void *This, void **handler);
    HRESULT (STDMETHODCALLTYPE *GetResults)(void *This, void **result);
} ScreamAsyncOperationVtbl;
_Static_assert(offsetof(ScreamAsyncOperationVtbl, put_Completed) == 6u * sizeof(void *), "IAsyncOperation::put_Completed slot");
_Static_assert(offsetof(ScreamAsyncOperationVtbl, get_Completed) == 7u * sizeof(void *), "IAsyncOperation::get_Completed slot");
_Static_assert(offsetof(ScreamAsyncOperationVtbl, GetResults) == 8u * sizeof(void *), "IAsyncOperation::GetResults slot");

static const GUID SCREAM_IID_IClosable = { 0x30d5a829, 0x7fa4, 0x4026, { 0x83, 0xbb, 0xd7, 0x5b, 0xae, 0x4e, 0xa9, 0x9e } };
static const GUID SCREAM_IID_IMemoryBuffer = { 0xfbc4dd2a, 0x245b, 0x11e4, { 0xaf, 0x98, 0x68, 0x94, 0x23, 0x26, 0x0c, 0xf8 } };
static const GUID SCREAM_IID_IMemoryBufferByteAccess = { 0x5b0d3235, 0x4dba, 0x4d44, { 0x86, 0x5e, 0x8f, 0x1d, 0x0e, 0x4f, 0xd0, 0x4d } };
static const GUID SCREAM_IID_ISoftwareBitmapFactory = { 0xc99feb69, 0x2d62, 0x4d47, { 0xa6, 0xb3, 0x4f, 0xdb, 0x6a, 0x07, 0xfd, 0xf8 } };
static const GUID SCREAM_IID_IOcrEngineStatics = { 0x5bffa85a, 0x3384, 0x3540, { 0x99, 0x40, 0x69, 0x91, 0x20, 0xd4, 0x28, 0xa8 } };
static const GUID SCREAM_IID_IAsyncInfo = { 0x00000036, 0x0000, 0x0000, { 0xc0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };

typedef struct ScreamWinRtApi {
    int loaded;
    HRESULT (WINAPI *RoInitialize)(int32_t init_type);
    void (WINAPI *RoUninitialize)(void);
    HRESULT (WINAPI *RoGetActivationFactory)(void *class_id, REFIID iid, void **factory);
    HRESULT (WINAPI *WindowsCreateString)(const wchar_t *source, uint32_t length, void **out);
    HRESULT (WINAPI *WindowsDeleteString)(void *string);
    const wchar_t *(WINAPI *WindowsGetStringRawBuffer)(void *string, uint32_t *length);
} ScreamWinRtApi;

static ScreamWinRtApi g_winrt_api = { 0, NULL, NULL, NULL, NULL, NULL, NULL };

static int scream_winrt_load(void) {
    if (g_winrt_api.loaded) {
        return 1;
    }
    HMODULE mod = LoadLibraryW(L"combase.dll");
    if (mod == NULL) {
        return 0;
    }
    g_winrt_api.RoInitialize = (HRESULT (WINAPI *)(int32_t))GetProcAddress(mod, "RoInitialize");
    g_winrt_api.RoUninitialize = (void (WINAPI *)(void))GetProcAddress(mod, "RoUninitialize");
    g_winrt_api.RoGetActivationFactory = (HRESULT (WINAPI *)(void *, REFIID, void **))GetProcAddress(mod, "RoGetActivationFactory");
    g_winrt_api.WindowsCreateString = (HRESULT (WINAPI *)(const wchar_t *, uint32_t, void **))GetProcAddress(mod, "WindowsCreateString");
    g_winrt_api.WindowsDeleteString = (HRESULT (WINAPI *)(void *))GetProcAddress(mod, "WindowsDeleteString");
    g_winrt_api.WindowsGetStringRawBuffer = (const wchar_t *(WINAPI *)(void *, uint32_t *))GetProcAddress(mod, "WindowsGetStringRawBuffer");
    if (g_winrt_api.RoInitialize == NULL || g_winrt_api.RoUninitialize == NULL || g_winrt_api.RoGetActivationFactory == NULL || g_winrt_api.WindowsCreateString == NULL || g_winrt_api.WindowsDeleteString == NULL || g_winrt_api.WindowsGetStringRawBuffer == NULL) {
        return 0;
    }
    g_winrt_api.loaded = 1;
    return 1;
}

static void *scream_winrt_hstring(const wchar_t *text) {
    if (text == NULL) {
        return NULL;
    }
    size_t len = wcslen(text);
    if (len > (size_t)UINT32_MAX) {
        return NULL;
    }
    void *out = NULL;
    if (FAILED(g_winrt_api.WindowsCreateString(text, (uint32_t)len, &out))) {
        return NULL;
    }
    return out;
}

static HRESULT scream_winrt_activation_factory(const wchar_t *class_name, REFIID iid, void **out) {
    *out = NULL;
    void *class_id = scream_winrt_hstring(class_name);
    if (class_id == NULL) {
        return E_FAIL;
    }
    HRESULT hr = g_winrt_api.RoGetActivationFactory(class_id, iid, out);
    g_winrt_api.WindowsDeleteString(class_id);
    return hr;
}

static void *scream_winrt_qi(void *obj, REFIID iid) {
    if (obj == NULL) {
        return NULL;
    }
    ScreamWinRtUnknownVtbl *vtbl = (ScreamWinRtUnknownVtbl *)(*(void **)obj);
    void *out = NULL;
    if (FAILED(vtbl->QueryInterface(obj, iid, &out))) {
        return NULL;
    }
    return out;
}

static void scream_winrt_release(void *obj) {
    if (obj != NULL) {
        ScreamWinRtUnknownVtbl *vtbl = (ScreamWinRtUnknownVtbl *)(*(void **)obj);
        vtbl->Release(obj);
    }
}

static void scream_winrt_close(void *obj) {
    void *closable = scream_winrt_qi(obj, &SCREAM_IID_IClosable);
    if (closable != NULL) {
        ScreamClosableVtbl *vtbl = (ScreamClosableVtbl *)(*(void **)closable);
        vtbl->Close(closable);
        scream_winrt_release(closable);
    }
}

static char *scream_winrt_hstring_utf8(void *hstr, size_t *out_len) {
    if (out_len != NULL) {
        *out_len = 0u;
    }
    if (hstr == NULL) {
        return NULL;
    }
    uint32_t wlen = 0u;
    const wchar_t *wbuf = g_winrt_api.WindowsGetStringRawBuffer(hstr, &wlen);
    if (wbuf == NULL) {
        return NULL;
    }
    if (wlen == 0u) {
        char *empty = (char *)malloc(1u);
        if (empty != NULL) {
            empty[0] = '\0';
        }
        return empty;
    }
    if (wlen > (uint32_t)INT_MAX) {
        return NULL;
    }
    int need = WideCharToMultiByte(CP_UTF8, 0u, wbuf, (int)wlen, NULL, 0, NULL, NULL);
    if (need <= 0) {
        return NULL;
    }
    char *buf = (char *)malloc((size_t)need + 1u);
    if (buf == NULL) {
        return NULL;
    }
    int got = WideCharToMultiByte(CP_UTF8, 0u, wbuf, (int)wlen, buf, need, NULL, NULL);
    if (got <= 0) {
        free(buf);
        return NULL;
    }
    buf[got] = '\0';
    if (out_len != NULL) {
        *out_len = (size_t)got;
    }
    return buf;
}

typedef struct ScreamVisionBlobCache {
    uint64_t key;
    uint8_t *bytes;
    size_t len;
} ScreamVisionBlobCache;

static ScreamVisionBlobCache g_win_ocr_cache = { 0u, NULL, 0u };

static uint64_t scream_win_vision_key(uint64_t tag, const uint8_t *data, size_t len, uint32_t w, uint32_t h) {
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
    if (c->bytes == NULL || c->key != key) {
        return -1;
    }
    size_t need = c->len;
    if (out != NULL && out_len >= need) {
        memcpy(out, c->bytes, need);
        scream_blob_cache_clear(c);
    }
    return (int64_t)need;
}

typedef struct ScreamByteBuf {
    uint8_t *data;
    size_t len;
    size_t cap;
} ScreamByteBuf;

static int scream_buf_reserve(ScreamByteBuf *b, size_t extra) {
    if (extra > SIZE_MAX - b->len) {
        return 0;
    }
    size_t need = b->len + extra;
    if (need <= b->cap) {
        return 1;
    }
    size_t cap = b->cap == 0u ? 256u : b->cap;
    while (cap < need) {
        if (cap > SIZE_MAX / 2u) {
            cap = need;
            break;
        }
        cap *= 2u;
    }
    uint8_t *grown = (uint8_t *)realloc(b->data, cap);
    if (grown == NULL) {
        return 0;
    }
    b->data = grown;
    b->cap = cap;
    return 1;
}

static int scream_buf_append(ScreamByteBuf *b, const void *data, size_t len) {
    if (len == 0u) {
        return 1;
    }
    if (!scream_buf_reserve(b, len)) {
        return 0;
    }
    memcpy(b->data + b->len, data, len);
    b->len += len;
    return 1;
}

static int scream_buf_append_str(ScreamByteBuf *b, const char *s) {
    return scream_buf_append(b, s, strlen(s));
}

static int scream_buf_append_byte(ScreamByteBuf *b, uint8_t c) {
    return scream_buf_append(b, &c, 1u);
}

static void scream_buf_free(ScreamByteBuf *b) {
    free(b->data);
    b->data = NULL;
    b->len = 0u;
    b->cap = 0u;
}

static int scream_json_escape(ScreamByteBuf *b, const char *s, size_t len) {
    static const char hex[] = "0123456789abcdef";
    for (size_t i = 0u; i < len; i++) {
        unsigned char c = (unsigned char)s[i];
        switch (c) {
            case '"':
                if (!scream_buf_append_str(b, "\\\"")) {
                    return 0;
                }
                break;
            case '\\':
                if (!scream_buf_append_str(b, "\\\\")) {
                    return 0;
                }
                break;
            case '\b':
                if (!scream_buf_append_str(b, "\\b")) {
                    return 0;
                }
                break;
            case '\f':
                if (!scream_buf_append_str(b, "\\f")) {
                    return 0;
                }
                break;
            case '\n':
                if (!scream_buf_append_str(b, "\\n")) {
                    return 0;
                }
                break;
            case '\r':
                if (!scream_buf_append_str(b, "\\r")) {
                    return 0;
                }
                break;
            case '\t':
                if (!scream_buf_append_str(b, "\\t")) {
                    return 0;
                }
                break;
            default:
                if (c < 0x20u) {
                    char esc[6] = { '\\', 'u', '0', '0', hex[(c >> 4) & 0x0fu], hex[c & 0x0fu] };
                    if (!scream_buf_append(b, esc, 6u)) {
                        return 0;
                    }
                } else {
                    if (!scream_buf_append_byte(b, (uint8_t)c)) {
                        return 0;
                    }
                }
                break;
        }
    }
    return 1;
}

typedef struct ScreamOcrTextLine {
    char *data;
    size_t len;
} ScreamOcrTextLine;

typedef struct ScreamOcrLineList {
    ScreamOcrTextLine *items;
    size_t count;
    size_t cap;
} ScreamOcrLineList;

static int scream_ocr_lines_push(ScreamOcrLineList *list, char *data, size_t len) {
    if (list->count == list->cap) {
        size_t cap = list->cap == 0u ? 16u : list->cap * 2u;
        if (cap > SIZE_MAX / sizeof(ScreamOcrTextLine)) {
            return 0;
        }
        ScreamOcrTextLine *items = (ScreamOcrTextLine *)realloc(list->items, cap * sizeof(ScreamOcrTextLine));
        if (items == NULL) {
            return 0;
        }
        list->items = items;
        list->cap = cap;
    }
    list->items[list->count].data = data;
    list->items[list->count].len = len;
    list->count++;
    return 1;
}

static void scream_ocr_lines_free(ScreamOcrLineList *list) {
    for (size_t i = 0u; i < list->count; i++) {
        free(list->items[i].data);
    }
    free(list->items);
    list->items = NULL;
    list->count = 0u;
    list->cap = 0u;
}

static int64_t scream_win_ocr_run_mta(const uint8_t *pixels, uint32_t w, uint32_t h, uint64_t cache_key, uint8_t *out, size_t out_len) {
    if (pixels == NULL || w == 0u || h == 0u) {
        return -1;
    }
    int64_t result_code = -3;
    void *statics = NULL;
    void *engine = NULL;
    void *factory = NULL;
    void *bitmap = NULL;
    void *buffer = NULL;
    void *memory = NULL;
    void *reference = NULL;
    void *access = NULL;
    void *operation = NULL;
    void *info = NULL;
    void *ocr_result = NULL;
    void *lines = NULL;
    uint8_t *scaled = NULL;
    char *text_utf8 = NULL;
    size_t text_len = 0u;
    ScreamByteBuf json = { NULL, 0u, 0u };
    ScreamOcrLineList list = { NULL, 0u, 0u };

    uint32_t max_dim = 2600u;
    if (FAILED(scream_winrt_activation_factory(L"Windows.Media.Ocr.OcrEngine", &SCREAM_IID_IOcrEngineStatics, &statics)) || statics == NULL) {
        goto cleanup;
    }
    ScreamOcrEngineStaticsVtbl *sv = (ScreamOcrEngineStaticsVtbl *)(*(void **)statics);
    uint32_t reported_max = 0u;
    if (SUCCEEDED(sv->get_MaxImageDimension(statics, &reported_max)) && reported_max >= 64u && reported_max <= 8192u) {
        max_dim = reported_max;
    }
    if (FAILED(sv->TryCreateFromUserProfileLanguages(statics, &engine))) {
        engine = NULL;
    }
    if (engine == NULL) {
        void *languages = NULL;
        if (SUCCEEDED(sv->get_AvailableRecognizerLanguages(statics, &languages)) && languages != NULL) {
            ScreamVectorViewVtbl *lv = (ScreamVectorViewVtbl *)(*(void **)languages);
            uint32_t language_count = 0u;
            if (SUCCEEDED(lv->get_Size(languages, &language_count))) {
                for (uint32_t i = 0u; i < language_count && engine == NULL; i++) {
                    void *language = NULL;
                    if (SUCCEEDED(lv->GetAt(languages, i, &language)) && language != NULL) {
                        if (FAILED(sv->TryCreateFromLanguage(statics, language, &engine))) {
                            engine = NULL;
                        }
                        scream_winrt_release(language);
                    }
                }
            }
            scream_winrt_release(languages);
        }
    }
    if (engine == NULL) {
        goto cleanup;
    }

    uint32_t tw = w;
    uint32_t th = h;
    if (tw > max_dim || th > max_dim) {
        if (tw >= th) {
            uint64_t new_h = ((uint64_t)th * (uint64_t)max_dim + (uint64_t)tw - 1u) / (uint64_t)tw;
            tw = max_dim;
            th = (uint32_t)(new_h == 0u ? 1u : new_h);
        } else {
            uint64_t new_w = ((uint64_t)tw * (uint64_t)max_dim + (uint64_t)th - 1u) / (uint64_t)th;
            th = max_dim;
            tw = (uint32_t)(new_w == 0u ? 1u : new_w);
        }
    }
    if (tw == 0u || th == 0u || tw > 16384u || th > 16384u) {
        goto cleanup;
    }
    size_t dst_bytes = (size_t)tw * (size_t)th * 4u;
    scaled = (uint8_t *)malloc(dst_bytes);
    if (scaled == NULL) {
        goto cleanup;
    }
    if (tw == w && th == h) {
        size_t n = (size_t)w * (size_t)h;
        for (size_t i = 0u; i < n; i++) {
            const uint8_t *sp = pixels + i * 4u;
            uint32_t a = sp[3];
            uint32_t r = sp[0];
            uint32_t g = sp[1];
            uint32_t b = sp[2];
            uint8_t *dp = scaled + i * 4u;
            dp[0] = (uint8_t)((b * a + 127u) / 255u);
            dp[1] = (uint8_t)((g * a + 127u) / 255u);
            dp[2] = (uint8_t)((r * a + 127u) / 255u);
            dp[3] = (uint8_t)a;
        }
    } else {
        for (uint32_t y = 0u; y < th; y++) {
            float fy = ((float)y + 0.5f) * (float)h / (float)th - 0.5f;
            if (fy < 0.0f) {
                fy = 0.0f;
            }
            if (fy > (float)(h - 1u)) {
                fy = (float)(h - 1u);
            }
            uint32_t y0 = (uint32_t)fy;
            uint32_t y1 = y0 + 1u < h ? y0 + 1u : y0;
            float wy = fy - (float)y0;
            for (uint32_t x = 0u; x < tw; x++) {
                float fx = ((float)x + 0.5f) * (float)w / (float)tw - 0.5f;
                if (fx < 0.0f) {
                    fx = 0.0f;
                }
                if (fx > (float)(w - 1u)) {
                    fx = (float)(w - 1u);
                }
                uint32_t x0 = (uint32_t)fx;
                uint32_t x1 = x0 + 1u < w ? x0 + 1u : x0;
                float wx = fx - (float)x0;
                const uint8_t *p00 = pixels + ((size_t)y0 * w + x0) * 4u;
                const uint8_t *p10 = pixels + ((size_t)y0 * w + x1) * 4u;
                const uint8_t *p01 = pixels + ((size_t)y1 * w + x0) * 4u;
                const uint8_t *p11 = pixels + ((size_t)y1 * w + x1) * 4u;
                float w00 = (1.0f - wx) * (1.0f - wy);
                float w10 = wx * (1.0f - wy);
                float w01 = (1.0f - wx) * wy;
                float w11 = wx * wy;
                float r = (float)p00[0] * w00 + (float)p10[0] * w10 + (float)p01[0] * w01 + (float)p11[0] * w11;
                float g = (float)p00[1] * w00 + (float)p10[1] * w10 + (float)p01[1] * w01 + (float)p11[1] * w11;
                float b = (float)p00[2] * w00 + (float)p10[2] * w10 + (float)p01[2] * w01 + (float)p11[2] * w11;
                float a = (float)p00[3] * w00 + (float)p10[3] * w10 + (float)p01[3] * w01 + (float)p11[3] * w11;
                if (r < 0.0f) r = 0.0f;
                if (r > 255.0f) r = 255.0f;
                if (g < 0.0f) g = 0.0f;
                if (g > 255.0f) g = 255.0f;
                if (b < 0.0f) b = 0.0f;
                if (b > 255.0f) b = 255.0f;
                if (a < 0.0f) a = 0.0f;
                if (a > 255.0f) a = 255.0f;
                uint32_t au = (uint32_t)(a + 0.5f);
                uint32_t ru = (uint32_t)(r + 0.5f);
                uint32_t gu = (uint32_t)(g + 0.5f);
                uint32_t bu = (uint32_t)(b + 0.5f);
                uint8_t *dp = scaled + ((size_t)y * tw + x) * 4u;
                dp[0] = (uint8_t)((bu * au + 127u) / 255u);
                dp[1] = (uint8_t)((gu * au + 127u) / 255u);
                dp[2] = (uint8_t)((ru * au + 127u) / 255u);
                dp[3] = (uint8_t)au;
            }
        }
    }

    if (FAILED(scream_winrt_activation_factory(L"Windows.Graphics.Imaging.SoftwareBitmap", &SCREAM_IID_ISoftwareBitmapFactory, &factory)) || factory == NULL) {
        goto cleanup;
    }
    ScreamSoftwareBitmapFactoryVtbl *fv = (ScreamSoftwareBitmapFactoryVtbl *)(*(void **)factory);
    if (FAILED(fv->CreateWithAlpha(factory, 87, (int32_t)tw, (int32_t)th, 0, &bitmap)) || bitmap == NULL) {
        goto cleanup;
    }
    ScreamSoftwareBitmapVtbl *bv = (ScreamSoftwareBitmapVtbl *)(*(void **)bitmap);
    if (FAILED(bv->LockBuffer(bitmap, 2, &buffer)) || buffer == NULL) {
        goto cleanup;
    }
    ScreamBitmapBufferVtbl *bbv = (ScreamBitmapBufferVtbl *)(*(void **)buffer);
    ScreamBitmapPlaneDescription desc;
    memset(&desc, 0, sizeof(desc));
    if (FAILED(bbv->GetPlaneDescription(buffer, 0, &desc))) {
        goto cleanup;
    }
    if (desc.width < (int32_t)tw || desc.height < (int32_t)th || desc.start_index < 0 || desc.stride < (int32_t)(tw * 4u)) {
        goto cleanup;
    }
    memory = scream_winrt_qi(buffer, &SCREAM_IID_IMemoryBuffer);
    if (memory == NULL) {
        goto cleanup;
    }
    ScreamMemoryBufferVtbl *mv = (ScreamMemoryBufferVtbl *)(*(void **)memory);
    if (FAILED(mv->CreateReference(memory, &reference)) || reference == NULL) {
        goto cleanup;
    }
    access = scream_winrt_qi(reference, &SCREAM_IID_IMemoryBufferByteAccess);
    if (access == NULL) {
        goto cleanup;
    }
    ScreamMemoryBufferByteAccessVtbl *av = (ScreamMemoryBufferByteAccessVtbl *)(*(void **)access);
    uint8_t *dst_base = NULL;
    uint32_t capacity = 0u;
    if (FAILED(av->GetBuffer(access, &dst_base, &capacity)) || dst_base == NULL) {
        goto cleanup;
    }
    size_t need_end = (size_t)desc.start_index + (size_t)(th - 1u) * (size_t)desc.stride + (size_t)tw * 4u;
    if (need_end > (size_t)capacity) {
        goto cleanup;
    }
    for (uint32_t y = 0u; y < th; y++) {
        memcpy(dst_base + (size_t)desc.start_index + (size_t)y * (size_t)desc.stride, scaled + (size_t)y * tw * 4u, (size_t)tw * 4u);
    }
    scream_winrt_release(access);
    access = NULL;
    scream_winrt_close(reference);
    scream_winrt_release(reference);
    reference = NULL;
    scream_winrt_release(memory);
    memory = NULL;
    scream_winrt_close(buffer);
    scream_winrt_release(buffer);
    buffer = NULL;
    free(scaled);
    scaled = NULL;

    ScreamOcrEngineVtbl *ev = (ScreamOcrEngineVtbl *)(*(void **)engine);
    if (FAILED(ev->RecognizeAsync(engine, bitmap, &operation)) || operation == NULL) {
        goto cleanup;
    }
    info = scream_winrt_qi(operation, &SCREAM_IID_IAsyncInfo);
    if (info == NULL) {
        goto cleanup;
    }
    ScreamAsyncInfoVtbl *iv = (ScreamAsyncInfoVtbl *)(*(void **)info);
    int32_t status = 0;
    ULONGLONG started = GetTickCount64();
    for (;;) {
        status = 0;
        if (FAILED(iv->get_Status(info, &status))) {
            goto cleanup;
        }
        if (status != 0) {
            break;
        }
        if (GetTickCount64() - started >= 15000u) {
            iv->Cancel(info);
            goto cleanup;
        }
        Sleep(1u);
    }
    if (status != 1) {
        goto cleanup;
    }
    ScreamAsyncOperationVtbl *ov = (ScreamAsyncOperationVtbl *)(*(void **)operation);
    if (FAILED(ov->GetResults(operation, &ocr_result)) || ocr_result == NULL) {
        goto cleanup;
    }

    ScreamOcrResultVtbl *rv = (ScreamOcrResultVtbl *)(*(void **)ocr_result);
    if (FAILED(rv->get_Lines(ocr_result, &lines)) || lines == NULL) {
        goto cleanup;
    }
    ScreamVectorViewVtbl *lv = (ScreamVectorViewVtbl *)(*(void **)lines);
    uint32_t line_count = 0u;
    if (FAILED(lv->get_Size(lines, &line_count))) {
        goto cleanup;
    }
    for (uint32_t i = 0u; i < line_count; i++) {
        void *line = NULL;
        if (FAILED(lv->GetAt(lines, i, &line)) || line == NULL) {
            continue;
        }
        ScreamOcrLineVtbl *linev = (ScreamOcrLineVtbl *)(*(void **)line);
        void *hstr = NULL;
        if (SUCCEEDED(linev->get_Text(line, &hstr)) && hstr != NULL) {
            size_t ulen = 0u;
            char *utf8 = scream_winrt_hstring_utf8(hstr, &ulen);
            g_winrt_api.WindowsDeleteString(hstr);
            if (utf8 != NULL) {
                if (!scream_ocr_lines_push(&list, utf8, ulen)) {
                    free(utf8);
                    scream_winrt_release(line);
                    goto cleanup;
                }
            }
        }
        scream_winrt_release(line);
    }
    scream_winrt_release(lines);
    lines = NULL;

    if (list.count > 0u) {
        size_t total = 0u;
        for (size_t i = 0u; i < list.count; i++) {
            if (i > 0u) {
                total++;
            }
            total += list.items[i].len;
        }
        text_utf8 = (char *)malloc(total + 1u);
        if (text_utf8 == NULL) {
            goto cleanup;
        }
        size_t pos = 0u;
        for (size_t i = 0u; i < list.count; i++) {
            if (i > 0u) {
                text_utf8[pos++] = '\n';
            }
            if (list.items[i].len > 0u) {
                memcpy(text_utf8 + pos, list.items[i].data, list.items[i].len);
                pos += list.items[i].len;
            }
        }
        text_utf8[pos] = '\0';
        text_len = pos;
    } else {
        void *text_hstr = NULL;
        if (SUCCEEDED(rv->get_Text(ocr_result, &text_hstr)) && text_hstr != NULL) {
            size_t raw_len = 0u;
            char *raw = scream_winrt_hstring_utf8(text_hstr, &raw_len);
            g_winrt_api.WindowsDeleteString(text_hstr);
            if (raw != NULL) {
                text_utf8 = raw;
                text_len = raw_len;
            }
        }
        if (text_utf8 == NULL) {
            text_utf8 = (char *)malloc(1u);
            if (text_utf8 == NULL) {
                goto cleanup;
            }
            text_utf8[0] = '\0';
            text_len = 0u;
        }
    }

    if (!scream_buf_append_str(&json, "{\"lines\":[")) {
        goto cleanup;
    }
    for (size_t i = 0u; i < list.count; i++) {
        if (i > 0u && !scream_buf_append_str(&json, ",")) {
            goto cleanup;
        }
        if (!scream_buf_append_str(&json, "\"") || !scream_json_escape(&json, list.items[i].data, list.items[i].len) || !scream_buf_append_str(&json, "\"")) {
            goto cleanup;
        }
    }
    if (!scream_buf_append_str(&json, "],\"qr\":[],\"text\":\"") || !scream_json_escape(&json, text_utf8, text_len) || !scream_buf_append_str(&json, "\",\"cjk_spaced\":true}")) {
        goto cleanup;
    }
    if (json.len == 0u || json.len > (size_t)INT64_MAX) {
        goto cleanup;
    }
    if (out != NULL && out_len >= json.len) {
        memcpy(out, json.data, json.len);
        scream_blob_cache_clear(&g_win_ocr_cache);
        result_code = (int64_t)json.len;
    } else {
        uint8_t *copy = (uint8_t *)malloc(json.len);
        if (copy == NULL) {
            goto cleanup;
        }
        memcpy(copy, json.data, json.len);
        scream_blob_cache_store(&g_win_ocr_cache, cache_key, copy, json.len);
        result_code = (int64_t)json.len;
    }

cleanup:
    free(text_utf8);
    scream_ocr_lines_free(&list);
    scream_buf_free(&json);
    free(scaled);
    if (info != NULL) {
        ScreamAsyncInfoVtbl *iv = (ScreamAsyncInfoVtbl *)(*(void **)info);
        iv->Close(info);
    }
    scream_winrt_release(info);
    scream_winrt_release(operation);
    scream_winrt_release(lines);
    scream_winrt_release(ocr_result);
    scream_winrt_release(access);
    if (reference != NULL) {
        scream_winrt_close(reference);
    }
    scream_winrt_release(reference);
    scream_winrt_release(memory);
    if (buffer != NULL) {
        scream_winrt_close(buffer);
    }
    scream_winrt_release(buffer);
    scream_winrt_release(bitmap);
    scream_winrt_release(factory);
    scream_winrt_release(engine);
    scream_winrt_release(statics);
    return result_code;
}

typedef struct ScreamOcrJob {
    const uint8_t *pixels;
    uint32_t w;
    uint32_t h;
    uint64_t cache_key;
    uint8_t *out;
    size_t out_len;
    int64_t result;
} ScreamOcrJob;

static DWORD WINAPI scream_win_ocr_thread_proc(LPVOID param) {
    ScreamOcrJob *job = (ScreamOcrJob *)param;
    job->result = -3;
    if (!scream_winrt_load()) {
        return 0u;
    }
    HRESULT ro_hr = g_winrt_api.RoInitialize(1);
    int ro_inited = 0;
    if (SUCCEEDED(ro_hr)) {
        ro_inited = 1;
    } else if (ro_hr != RPC_E_CHANGED_MODE) {
        return 0u;
    }
    job->result = scream_win_ocr_run_mta(job->pixels, job->w, job->h, job->cache_key, job->out, job->out_len);
    if (ro_inited) {
        g_winrt_api.RoUninitialize();
    }
    return 0u;
}

static int64_t scream_ocr_process(const uint8_t *pixels, uint32_t w, uint32_t h, uint64_t cache_key, uint8_t *out, size_t out_len) {
    if (pixels == NULL || w == 0u || h == 0u) {
        return -1;
    }
    if (!scream_winrt_load()) {
        return -3;
    }
    ScreamOcrJob job;
    memset(&job, 0, sizeof(job));
    job.pixels = pixels;
    job.w = w;
    job.h = h;
    job.cache_key = cache_key;
    job.out = out;
    job.out_len = out_len;
    job.result = -3;
    HANDLE thread = CreateThread(NULL, 0u, scream_win_ocr_thread_proc, &job, 0u, NULL);
    if (thread == NULL) {
        return -3;
    }
    DWORD wait = WaitForSingleObject(thread, INFINITE);
    CloseHandle(thread);
    if (wait != WAIT_OBJECT_0) {
        return -3;
    }
    return job.result;
}

int64_t scream_ocr_image(const uint8_t *data, size_t data_len, uint8_t *out, size_t out_len) {
    if (data == NULL || data_len == 0u) {
        return -1;
    }
    if (out == NULL && out_len > 0u) {
        return -1;
    }
    uint64_t key = scream_win_vision_key(0x4f435249ULL, data, data_len, 0u, 0u);
    int64_t cached = scream_blob_cache_try_take(&g_win_ocr_cache, key, out, out_len);
    if (cached >= 0) {
        return cached;
    }
    uint8_t *pixels = NULL;
    uint32_t width = 0u;
    uint32_t height = 0u;
    if (scream_win_wic_decode(data, data_len, 0, &pixels, &width, &height) != 0 || pixels == NULL) {
        return -2;
    }
    int64_t rc = scream_ocr_process(pixels, width, height, key, out, out_len);
    free(pixels);
    return rc;
}

int64_t scream_ocr_rgba(const uint8_t *pixels, size_t pixels_len, uint32_t w, uint32_t h, uint8_t *out, size_t out_len) {
    if (pixels == NULL || pixels_len == 0u || w == 0u || h == 0u) {
        return -1;
    }
    if (out == NULL && out_len > 0u) {
        return -1;
    }
    size_t sw = (size_t)w;
    size_t sh = (size_t)h;
    if (sh > SIZE_MAX / 4u / sw) {
        return -2;
    }
    if (pixels_len < sw * sh * 4u) {
        return -2;
    }
    uint64_t key = scream_win_vision_key(0x4f435252ULL, pixels, pixels_len, w, h);
    int64_t cached = scream_blob_cache_try_take(&g_win_ocr_cache, key, out, out_len);
    if (cached >= 0) {
        return cached;
    }
    return scream_ocr_process(pixels, w, h, key, out, out_len);
}

int64_t scream_subject_cutout_rgba(const uint8_t *pixels, size_t pixels_len, uint32_t w, uint32_t h, uint8_t *out, size_t out_len) {
    (void)pixels;
    (void)pixels_len;
    (void)w;
    (void)h;
    (void)out;
    (void)out_len;
    return -5;
}
