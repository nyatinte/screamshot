#ifndef SCREAMSHOT_WIN_H
#define SCREAMSHOT_WIN_H

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef UNICODE
#define UNICODE
#endif
#ifndef _UNICODE
#define _UNICODE
#endif
#ifndef COBJMACROS
#define COBJMACROS
#endif
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#ifndef WINVER
#define WINVER 0x0A00
#endif
#ifndef NTDDI_VERSION
#define NTDDI_VERSION 0x0A000000
#endif

#include <windows.h>
#include <objbase.h>
#include <objidl.h>
#include <shellapi.h>
#include <commdlg.h>
#include <shcore.h>
#include <shellscalingapi.h>
#include <dwmapi.h>
#include <wincodec.h>
#include <mmsystem.h>
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>
#include <math.h>
#include <limits.h>

extern int32_t scream_win_picker_active;

HWND scream_win_clipboard_owner(void);
HWND scream_win_main_hwnd(void);
int64_t scream_take_url(uint8_t *out, size_t out_len);
int32_t scream_win_handle_url_arg(const uint8_t *url, size_t url_len);
int32_t scream_win_set_clipboard_image(const uint8_t *png, size_t png_len);

static inline void scream_win_store_u32(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v & 0xffu);
    p[1] = (uint8_t)((v >> 8) & 0xffu);
    p[2] = (uint8_t)((v >> 16) & 0xffu);
    p[3] = (uint8_t)((v >> 24) & 0xffu);
}

static inline uint32_t scream_win_load_u32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static inline void scream_win_store_u64(uint8_t *p, uint64_t v) {
    for (int i = 0; i < 8; i++) {
        p[i] = (uint8_t)((v >> (8 * i)) & 0xffu);
    }
}

static inline uint64_t scream_win_load_u64(const uint8_t *p) {
    uint64_t v = 0u;
    for (int i = 0; i < 8; i++) {
        v |= ((uint64_t)p[i]) << (8 * i);
    }
    return v;
}

static inline void scream_win_store_f64(uint8_t *p, double v) {
    uint64_t bits = 0u;
    memcpy(&bits, &v, sizeof(bits));
    scream_win_store_u64(p, bits);
}

static inline void scream_win_write_meta(uint8_t *meta, size_t meta_len, uint32_t w, uint32_t h, int32_t px_x, int32_t px_y, double scale) {
    if (meta == NULL || meta_len < 20u) {
        return;
    }
    memset(meta, 0, 20u);
    scream_win_store_u32(meta, w);
    scream_win_store_u32(meta + 4u, h);
    scream_win_store_u32(meta + 8u, (uint32_t)px_x);
    scream_win_store_u32(meta + 12u, (uint32_t)px_y);
    uint32_t milli = scale > 0.0 ? (uint32_t)(scale * 1000.0 + 0.5) : 1000u;
    scream_win_store_u32(meta + 16u, milli);
}

static inline void scream_win_enable_dpi_awareness(void) {
    HMODULE user = GetModuleHandleW(L"user32.dll");
    if (user != NULL) {
        typedef BOOL (WINAPI *ScreamSetDpiContext)(void *);
        ScreamSetDpiContext fn = (ScreamSetDpiContext)GetProcAddress(user, "SetProcessDpiAwarenessContext");
        if (fn != NULL) {
            if (fn((void *)(intptr_t)-4)) {
                return;
            }
        }
    }
    SetProcessDPIAware();
}

static inline double scream_win_monitor_scale_at(int x, int y) {
    POINT pt;
    pt.x = x;
    pt.y = y;
    HMONITOR mon = MonitorFromPoint(pt, MONITOR_DEFAULTTONEAREST);
    UINT dpi_x = 96u;
    UINT dpi_y = 96u;
    if (mon != NULL) {
        if (FAILED(GetDpiForMonitor(mon, MDT_EFFECTIVE_DPI, &dpi_x, &dpi_y))) {
            dpi_x = 96u;
            dpi_y = 96u;
        }
    }
    if (dpi_x == 0u) {
        dpi_x = 96u;
    }
    return (double)dpi_x / 96.0;
}

static inline wchar_t *scream_win_utf8_to_wide_ex(const uint8_t *text, size_t text_len, DWORD flags, size_t *out_len) {
    if (out_len != NULL) {
        *out_len = 0u;
    }
    if (text == NULL) {
        return NULL;
    }
    if (text_len > (size_t)INT_MAX) {
        return NULL;
    }
    int need = MultiByteToWideChar(CP_UTF8, flags, (const char *)text, (int)text_len, NULL, 0);
    if (need <= 0) {
        return NULL;
    }
    wchar_t *wide = (wchar_t *)malloc(((size_t)need + 1u) * sizeof(wchar_t));
    if (wide == NULL) {
        return NULL;
    }
    int got = MultiByteToWideChar(CP_UTF8, flags, (const char *)text, (int)text_len, wide, need);
    if (got <= 0) {
        free(wide);
        return NULL;
    }
    wide[got] = L'\0';
    if (out_len != NULL) {
        *out_len = (size_t)got;
    }
    return wide;
}

static inline wchar_t *scream_win_utf8_to_wide(const uint8_t *text, size_t text_len, size_t *out_len) {
    return scream_win_utf8_to_wide_ex(text, text_len, 0u, out_len);
}

static inline int64_t scream_win_wide_to_utf8(const wchar_t *wide, int wide_len, uint8_t *out, size_t out_len) {
    if (wide == NULL || wide_len <= 0) {
        return 0;
    }
    int need = WideCharToMultiByte(CP_UTF8, 0u, wide, wide_len, NULL, 0, NULL, NULL);
    if (need <= 0) {
        return 0;
    }
    if (out == NULL || out_len < (size_t)need) {
        return (int64_t)need;
    }
    WideCharToMultiByte(CP_UTF8, 0u, wide, wide_len, (char *)out, need, NULL, NULL);
    return (int64_t)need;
}

static inline uint8_t *scream_win_read_file_all(const wchar_t *path, size_t *out_len) {
    if (out_len != NULL) {
        *out_len = 0u;
    }
    HANDLE file = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (file == INVALID_HANDLE_VALUE) {
        return NULL;
    }
    LARGE_INTEGER size;
    if (!GetFileSizeEx(file, &size) || size.QuadPart <= 0 || (ULONGLONG)size.QuadPart > (ULONGLONG)SIZE_MAX) {
        CloseHandle(file);
        return NULL;
    }
    size_t total = (size_t)size.QuadPart;
    uint8_t *buffer = (uint8_t *)malloc(total);
    if (buffer == NULL) {
        CloseHandle(file);
        return NULL;
    }
    size_t got = 0u;
    while (got < total) {
        size_t remaining = total - got;
        DWORD chunk = (DWORD)(remaining > 0x40000000u ? 0x40000000u : remaining);
        DWORD read = 0u;
        if (!ReadFile(file, buffer + got, chunk, &read, NULL) || read == 0u) {
            free(buffer);
            CloseHandle(file);
            return NULL;
        }
        got += (size_t)read;
    }
    CloseHandle(file);
    if (out_len != NULL) {
        *out_len = total;
    }
    return buffer;
}

static inline int scream_win_com_begin(void) {
    HRESULT hr = CoInitializeEx(NULL, COINIT_APARTMENTTHREADED);
    return SUCCEEDED(hr) ? 1 : 0;
}

static inline void scream_win_com_end(int did_begin) {
    if (did_begin) {
        CoUninitialize();
    }
}

static inline void scream_win_release_iunknown(IUnknown *obj) {
    if (obj != NULL) {
        obj->lpVtbl->Release(obj);
    }
}

static inline int32_t scream_win_wic_decode(const uint8_t *data, size_t data_len, int32_t to_bgra, uint8_t **out_pixels, uint32_t *out_w, uint32_t *out_h) {
    if (out_pixels != NULL) {
        *out_pixels = NULL;
    }
    if (out_w != NULL) {
        *out_w = 0u;
    }
    if (out_h != NULL) {
        *out_h = 0u;
    }
    if (data == NULL || data_len == 0u || out_pixels == NULL || out_w == NULL || out_h == NULL) {
        return -2;
    }
    if (data_len > (size_t)UINT_MAX) {
        return -2;
    }
    int com = scream_win_com_begin();
    IWICImagingFactory *factory = NULL;
    IWICStream *stream = NULL;
    IWICBitmapDecoder *decoder = NULL;
    IWICBitmapFrameDecode *frame = NULL;
    IWICFormatConverter *converter = NULL;
    uint8_t *buffer = NULL;
    int32_t result = -2;
    HRESULT hr = CoCreateInstance(&CLSID_WICImagingFactory, NULL, CLSCTX_INPROC_SERVER, &IID_IWICImagingFactory, (void **)&factory);
    if (SUCCEEDED(hr) && factory != NULL) {
        hr = factory->lpVtbl->CreateStream(factory, &stream);
        if (SUCCEEDED(hr) && stream != NULL) {
            hr = stream->lpVtbl->InitializeFromMemory(stream, (BYTE *)data, (DWORD)data_len);
        }
        if (SUCCEEDED(hr) && stream != NULL) {
            hr = factory->lpVtbl->CreateDecoderFromStream(factory, (IStream *)stream, NULL, WICDecodeMetadataCacheOnLoad, &decoder);
        }
        if (SUCCEEDED(hr) && decoder != NULL) {
            hr = decoder->lpVtbl->GetFrame(decoder, 0u, &frame);
        }
        UINT width = 0u;
        UINT height = 0u;
        if (SUCCEEDED(hr) && frame != NULL) {
            hr = frame->lpVtbl->GetSize(frame, &width, &height);
        }
        if (SUCCEEDED(hr) && width > 0u && height > 0u) {
            hr = factory->lpVtbl->CreateFormatConverter(factory, &converter);
        }
        if (SUCCEEDED(hr) && converter != NULL) {
            WICPixelFormatGUID format = to_bgra ? GUID_WICPixelFormat32bppBGRA : GUID_WICPixelFormat32bppRGBA;
            hr = converter->lpVtbl->Initialize(converter, (IWICBitmapSource *)frame, &format, WICBitmapDitherTypeNone, NULL, 0.0, WICBitmapPaletteTypeCustom);
        }
        if (SUCCEEDED(hr) && converter != NULL && width > 0u && height > 0u) {
            size_t stride = (size_t)width * 4u;
            if (height <= SIZE_MAX / stride) {
                size_t total = stride * (size_t)height;
                if (total <= (size_t)UINT_MAX && stride <= (size_t)UINT_MAX) {
                    buffer = (uint8_t *)malloc(total);
                    if (buffer != NULL) {
                        hr = converter->lpVtbl->CopyPixels(converter, NULL, (UINT)stride, (UINT)total, buffer);
                        if (SUCCEEDED(hr)) {
                            *out_pixels = buffer;
                            *out_w = (uint32_t)width;
                            *out_h = (uint32_t)height;
                            buffer = NULL;
                            result = 0;
                        }
                    } else {
                        result = -1;
                    }
                }
            }
        }
    }
    if (buffer != NULL) {
        free(buffer);
    }
    scream_win_release_iunknown((IUnknown *)converter);
    scream_win_release_iunknown((IUnknown *)frame);
    scream_win_release_iunknown((IUnknown *)decoder);
    scream_win_release_iunknown((IUnknown *)stream);
    scream_win_release_iunknown((IUnknown *)factory);
    scream_win_com_end(com);
    return result;
}

static inline int32_t scream_win_wic_encode_png(const uint8_t *bgra, uint32_t width, uint32_t height, uint8_t **out_bytes, size_t *out_len) {
    if (out_bytes != NULL) {
        *out_bytes = NULL;
    }
    if (out_len != NULL) {
        *out_len = 0u;
    }
    if (bgra == NULL || width == 0u || height == 0u || out_bytes == NULL || out_len == NULL) {
        return -2;
    }
    size_t stride = (size_t)width * 4u;
    if (height > SIZE_MAX / stride) {
        return -1;
    }
    size_t total = stride * (size_t)height;
    if (total > (size_t)UINT_MAX || stride > (size_t)UINT_MAX) {
        return -1;
    }
    int com = scream_win_com_begin();
    IWICImagingFactory *factory = NULL;
    IStream *stream = NULL;
    IWICBitmapEncoder *encoder = NULL;
    IWICBitmapFrameEncode *frame = NULL;
    uint8_t *buffer = NULL;
    int32_t result = -2;
    HRESULT hr = CreateStreamOnHGlobal(NULL, TRUE, &stream);
    if (SUCCEEDED(hr) && stream != NULL) {
        hr = CoCreateInstance(&CLSID_WICImagingFactory, NULL, CLSCTX_INPROC_SERVER, &IID_IWICImagingFactory, (void **)&factory);
    }
    if (SUCCEEDED(hr) && factory != NULL) {
        hr = factory->lpVtbl->CreateEncoder(factory, &GUID_ContainerFormatPng, NULL, &encoder);
    }
    if (SUCCEEDED(hr) && encoder != NULL) {
        hr = encoder->lpVtbl->Initialize(encoder, stream, WICBitmapEncoderNoCache);
    }
    if (SUCCEEDED(hr) && encoder != NULL) {
        hr = encoder->lpVtbl->CreateNewFrame(encoder, &frame, NULL);
    }
    if (SUCCEEDED(hr) && frame != NULL) {
        hr = frame->lpVtbl->Initialize(frame, NULL);
    }
    if (SUCCEEDED(hr) && frame != NULL) {
        hr = frame->lpVtbl->SetSize(frame, width, height);
    }
    WICPixelFormatGUID format = GUID_WICPixelFormat32bppBGRA;
    if (SUCCEEDED(hr) && frame != NULL) {
        hr = frame->lpVtbl->SetPixelFormat(frame, &format);
    }
    if (SUCCEEDED(hr) && frame != NULL) {
        hr = frame->lpVtbl->WritePixels(frame, height, (UINT)stride, (UINT)total, (BYTE *)bgra);
    }
    if (SUCCEEDED(hr) && frame != NULL) {
        hr = frame->lpVtbl->Commit(frame);
    }
    if (SUCCEEDED(hr) && encoder != NULL) {
        hr = encoder->lpVtbl->Commit(encoder);
    }
    if (SUCCEEDED(hr) && stream != NULL) {
        LARGE_INTEGER zero;
        memset(&zero, 0, sizeof(zero));
        hr = stream->lpVtbl->Seek(stream, zero, STREAM_SEEK_SET, NULL);
        STATSTG stat;
        memset(&stat, 0, sizeof(stat));
        if (SUCCEEDED(hr)) {
            hr = stream->lpVtbl->Stat(stream, &stat, STATFLAG_NONAME);
        }
        if (SUCCEEDED(hr) && stat.cbSize.QuadPart > 0u && stat.cbSize.QuadPart <= (ULONGLONG)SIZE_MAX) {
            size_t size = (size_t)stat.cbSize.QuadPart;
            buffer = (uint8_t *)malloc(size);
            if (buffer != NULL) {
                ULONG read = 0u;
                hr = stream->lpVtbl->Read(stream, buffer, (ULONG)size, &read);
                if (SUCCEEDED(hr) && read == (ULONG)size) {
                    *out_bytes = buffer;
                    *out_len = size;
                    buffer = NULL;
                    result = 0;
                }
            } else {
                result = -1;
            }
        }
    }
    if (buffer != NULL) {
        free(buffer);
    }
    scream_win_release_iunknown((IUnknown *)frame);
    scream_win_release_iunknown((IUnknown *)encoder);
    scream_win_release_iunknown((IUnknown *)factory);
    scream_win_release_iunknown((IUnknown *)stream);
    scream_win_com_end(com);
    return result;
}

#endif
