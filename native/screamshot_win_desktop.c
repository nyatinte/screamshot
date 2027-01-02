#include "screamshot_win.h"
#include <shlobj.h>

static uint8_t *g_clipboard_png_cache = NULL;
static size_t g_clipboard_png_len = 0u;
static uint8_t *g_clipboard_text_cache = NULL;
static size_t g_clipboard_text_len = 0u;
static uint8_t *g_choose_image_cache = NULL;
static size_t g_choose_image_len = 0u;
static uint8_t *g_choose_save_cache = NULL;
static size_t g_choose_save_len = 0u;
static uint8_t *g_working_dir_cache = NULL;
static size_t g_working_dir_len = 0u;

static int scream_win_wide_ends_with_ci(const wchar_t *text, const wchar_t *suffix) {
    size_t tlen = wcslen(text);
    size_t slen = wcslen(suffix);
    if (slen > tlen) {
        return 0;
    }
    const wchar_t *tail = text + (tlen - slen);
    for (size_t i = 0u; i < slen; i++) {
        wchar_t a = tail[i];
        wchar_t b = suffix[i];
        if (a >= L'A' && a <= L'Z') {
            a = (wchar_t)(a - L'A' + L'a');
        }
        if (b >= L'A' && b <= L'Z') {
            b = (wchar_t)(b - L'A' + L'a');
        }
        if (a != b) {
            return 0;
        }
    }
    return 1;
}

static int scream_win_path_has_extension(const wchar_t *path) {
    const wchar_t *base = path;
    for (const wchar_t *p = path; *p != L'\0'; p++) {
        if (*p == L'\\' || *p == L'/') {
            base = p + 1;
        }
    }
    const wchar_t *dot = NULL;
    for (const wchar_t *p = base; *p != L'\0'; p++) {
        if (*p == L'.') {
            dot = p;
        }
    }
    return dot != NULL && dot[1] != L'\0';
}

static int scream_win_open_clipboard(HWND owner) {
    for (int i = 0; i < 20; i++) {
        if (OpenClipboard(owner)) {
            return 1;
        }
        Sleep(10u);
    }
    return 0;
}

static int64_t scream_win_take_cached(uint8_t **cache, size_t *cache_len, uint8_t *out, size_t out_len) {
    if (*cache == NULL) {
        return 0;
    }
    size_t need = *cache_len;
    if (out == NULL || out_len < need) {
        return (int64_t)need;
    }
    memcpy(out, *cache, need);
    free(*cache);
    *cache = NULL;
    *cache_len = 0u;
    return (int64_t)need;
}

static void scream_win_store_cached(uint8_t **cache, size_t *cache_len, const uint8_t *data, size_t len) {
    free(*cache);
    *cache = NULL;
    *cache_len = 0u;
    if (data == NULL || len == 0u) {
        return;
    }
    uint8_t *copy = (uint8_t *)malloc(len);
    if (copy == NULL) {
        return;
    }
    memcpy(copy, data, len);
    *cache = copy;
    *cache_len = len;
}

static int scream_win_dib_to_bgra(HGLOBAL handle, uint8_t **out_pixels, uint32_t *out_w, uint32_t *out_h) {
    if (handle == NULL || out_pixels == NULL || out_w == NULL || out_h == NULL) {
        return 0;
    }
    SIZE_T size = GlobalSize(handle);
    if (size < sizeof(BITMAPINFOHEADER)) {
        return 0;
    }
    const uint8_t *data = (const uint8_t *)GlobalLock(handle);
    if (data == NULL) {
        return 0;
    }
    BITMAPINFOHEADER header;
    memcpy(&header, data, sizeof(header));
    int ok = 0;
    if (header.biWidth > 0 && header.biHeight != 0 && header.biPlanes == 1) {
        int width = (int)header.biWidth;
        int height = header.biHeight < 0 ? -(int)header.biHeight : (int)header.biHeight;
        int top_down = header.biHeight < 0;
        int bpp = (int)header.biBitCount;
        uint32_t compression = header.biCompression;
        if ((bpp == 24 || bpp == 32) && width > 0 && height > 0 && width <= 32768 && height <= 32768) {
            if (compression == BI_RGB || compression == BI_BITFIELDS) {
                size_t header_size = (size_t)header.biSize;
                if (header_size < sizeof(BITMAPINFOHEADER)) {
                    header_size = sizeof(BITMAPINFOHEADER);
                }
                int explicit_alpha = 0;
                if (compression == BI_BITFIELDS && header_size >= 56u && size >= 56u) {
                    uint32_t alpha_mask = 0u;
                    memcpy(&alpha_mask, data + 52u, sizeof(alpha_mask));
                    explicit_alpha = alpha_mask != 0u ? 1 : 0;
                }
                size_t extra_masks = 0u;
                if (compression == BI_BITFIELDS && header_size == sizeof(BITMAPINFOHEADER)) {
                    extra_masks = 12u;
                }
                size_t offset = header_size + extra_masks;
                size_t stride = (((size_t)width * (size_t)bpp + 31u) / 32u) * 4u;
                if (stride > 0u && (size_t)height <= (SIZE_MAX - offset) / stride) {
                    size_t data_bytes = (size_t)height * stride;
                    if (offset <= size && data_bytes <= size - offset) {
                        size_t need = (size_t)width * (size_t)height * 4u;
                        uint8_t *pixels = (uint8_t *)malloc(need);
                        if (pixels != NULL) {
                            for (int y = 0; y < height; y++) {
                                int src_y = top_down ? y : (height - 1 - y);
                                const uint8_t *row = data + offset + (size_t)src_y * stride;
                                uint8_t *dst = pixels + (size_t)y * (size_t)width * 4u;
                                if (bpp == 32) {
                                    for (int x = 0; x < width; x++) {
                                        uint8_t b = row[x * 4 + 0];
                                        uint8_t g = row[x * 4 + 1];
                                        uint8_t r = row[x * 4 + 2];
                                        uint8_t a = row[x * 4 + 3];
                                        dst[x * 4 + 0] = b;
                                        dst[x * 4 + 1] = g;
                                        dst[x * 4 + 2] = r;
                                        dst[x * 4 + 3] = a;
                                    }
                                } else {
                                    for (int x = 0; x < width; x++) {
                                        uint8_t b = row[x * 3 + 0];
                                        uint8_t g = row[x * 3 + 1];
                                        uint8_t r = row[x * 3 + 2];
                                        dst[x * 4 + 0] = b;
                                        dst[x * 4 + 1] = g;
                                        dst[x * 4 + 2] = r;
                                        dst[x * 4 + 3] = 255u;
                                    }
                                }
                            }
                            if (bpp == 32 && compression == BI_RGB && !explicit_alpha) {
                                size_t count = (size_t)width * (size_t)height;
                                int any_alpha = 0;
                                for (size_t i = 0u; i < count; i++) {
                                    if (pixels[i * 4u + 3u] != 0u) {
                                        any_alpha = 1;
                                        break;
                                    }
                                }
                                if (!any_alpha) {
                                    for (size_t i = 0u; i < count; i++) {
                                        pixels[i * 4u + 3u] = 255u;
                                    }
                                }
                            }
                            *out_pixels = pixels;
                            *out_w = (uint32_t)width;
                            *out_h = (uint32_t)height;
                            ok = 1;
                        }
                    }
                }
            }
        }
    }
    GlobalUnlock(handle);
    return ok;
}

static HGLOBAL scream_win_bgra_to_dib_handle(const uint8_t *bgra, uint32_t width, uint32_t height) {
    if (bgra == NULL || width == 0u || height == 0u) {
        return NULL;
    }
    size_t row = (size_t)width * 4u;
    if (height > SIZE_MAX / row) {
        return NULL;
    }
    size_t total = row * (size_t)height;
    size_t header = sizeof(BITMAPINFOHEADER);
    if (total > (size_t)UINT32_MAX || total > SIZE_MAX - header) {
        return NULL;
    }
    HGLOBAL global = GlobalAlloc(GMEM_MOVEABLE, header + total);
    if (global == NULL) {
        return NULL;
    }
    uint8_t *dst = (uint8_t *)GlobalLock(global);
    if (dst == NULL) {
        GlobalFree(global);
        return NULL;
    }
    BITMAPINFOHEADER info;
    memset(&info, 0, sizeof(info));
    info.biSize = sizeof(BITMAPINFOHEADER);
    info.biWidth = (LONG)width;
    info.biHeight = (LONG)height;
    info.biPlanes = 1;
    info.biBitCount = 32;
    info.biCompression = BI_RGB;
    info.biSizeImage = (DWORD)total;
    memcpy(dst, &info, header);
    for (uint32_t y = 0u; y < height; y++) {
        const uint8_t *src_row = bgra + (size_t)(height - 1u - y) * row;
        uint8_t *dst_row = dst + header + (size_t)y * row;
        for (uint32_t x = 0u; x < width; x++) {
            uint32_t alpha = src_row[x * 4u + 3u];
            for (uint32_t c = 0u; c < 3u; c++) {
                uint32_t value = ((uint32_t)src_row[x * 4u + c] * alpha + 255u * (255u - alpha) + 127u) / 255u;
                dst_row[x * 4u + c] = (uint8_t)value;
            }
            dst_row[x * 4u + 3u] = 255u;
        }
    }
    GlobalUnlock(global);
    return global;
}

static HGLOBAL scream_win_bgra_to_dibv5_handle(const uint8_t *bgra, uint32_t width, uint32_t height) {
    if (bgra == NULL || width == 0u || height == 0u) {
        return NULL;
    }
    size_t row = (size_t)width * 4u;
    if (height > SIZE_MAX / row) {
        return NULL;
    }
    size_t total = row * (size_t)height;
    size_t header = sizeof(BITMAPV5HEADER);
    if (total > (size_t)UINT32_MAX || total > SIZE_MAX - header) {
        return NULL;
    }
    HGLOBAL global = GlobalAlloc(GMEM_MOVEABLE, header + total);
    if (global == NULL) {
        return NULL;
    }
    uint8_t *dst = (uint8_t *)GlobalLock(global);
    if (dst == NULL) {
        GlobalFree(global);
        return NULL;
    }
    BITMAPV5HEADER info;
    memset(&info, 0, sizeof(info));
    info.bV5Size = sizeof(BITMAPV5HEADER);
    info.bV5Width = (LONG)width;
    info.bV5Height = (LONG)height;
    info.bV5Planes = 1;
    info.bV5BitCount = 32;
    info.bV5Compression = BI_BITFIELDS;
    info.bV5SizeImage = (DWORD)total;
    info.bV5RedMask = 0x00FF0000u;
    info.bV5GreenMask = 0x0000FF00u;
    info.bV5BlueMask = 0x000000FFu;
    info.bV5AlphaMask = 0xFF000000u;
    info.bV5CSType = LCS_sRGB;
    info.bV5Intent = LCS_GM_IMAGES;
    memcpy(dst, &info, header);
    for (uint32_t y = 0u; y < height; y++) {
        const uint8_t *src_row = bgra + (size_t)(height - 1u - y) * row;
        uint8_t *dst_row = dst + header + (size_t)y * row;
        memcpy(dst_row, src_row, row);
    }
    GlobalUnlock(global);
    return global;
}

int64_t scream_win_clipboard_image(uint8_t *out, size_t out_len) {
    if (out == NULL || out_len == 0u) {
        scream_win_store_cached(&g_clipboard_png_cache, &g_clipboard_png_len, NULL, 0u);
        uint8_t *png = NULL;
        size_t png_len = 0u;
        if (scream_win_open_clipboard(NULL)) {
            UINT png_format = RegisterClipboardFormatW(L"PNG");
            if (png_format != 0u && IsClipboardFormatAvailable(png_format)) {
                HANDLE handle = GetClipboardData(png_format);
                if (handle != NULL) {
                    SIZE_T size = GlobalSize(handle);
                    const void *locked = GlobalLock(handle);
                    if (locked != NULL && size > 0u) {
                        png = (uint8_t *)malloc(size);
                        if (png != NULL) {
                            memcpy(png, locked, size);
                            png_len = (size_t)size;
                        }
                    }
                    if (locked != NULL) {
                        GlobalUnlock(handle);
                    }
                }
            }
            if (png == NULL) {
                UINT formats[2];
                formats[0] = CF_DIBV5;
                formats[1] = CF_DIB;
                for (int i = 0; i < 2 && png == NULL; i++) {
                    if (!IsClipboardFormatAvailable(formats[i])) {
                        continue;
                    }
                    HANDLE handle = GetClipboardData(formats[i]);
                    if (handle == NULL) {
                        continue;
                    }
                    uint8_t *bgra = NULL;
                    uint32_t w = 0u;
                    uint32_t h = 0u;
                    if (scream_win_dib_to_bgra(handle, &bgra, &w, &h)) {
                        uint8_t *encoded = NULL;
                        size_t encoded_len = 0u;
                        if (scream_win_wic_encode_png(bgra, w, h, &encoded, &encoded_len) == 0 && encoded != NULL) {
                            png = encoded;
                            png_len = encoded_len;
                        }
                        free(bgra);
                    }
                }
            }
            CloseClipboard();
        }
        if (png == NULL || png_len == 0u) {
            free(png);
            return 0;
        }
        g_clipboard_png_cache = png;
        g_clipboard_png_len = png_len;
        return (int64_t)png_len;
    }
    if (g_clipboard_png_cache == NULL) {
        return 0;
    }
    return scream_win_take_cached(&g_clipboard_png_cache, &g_clipboard_png_len, out, out_len);
}

int32_t scream_win_set_clipboard_image(const uint8_t *png, size_t png_len) {
    if (png == NULL || png_len == 0u) {
        return 0;
    }
    uint8_t *bgra = NULL;
    uint32_t w = 0u;
    uint32_t h = 0u;
    if (scream_win_wic_decode(png, png_len, 1, &bgra, &w, &h) != 0 || bgra == NULL) {
        return 0;
    }
    HGLOBAL dibv5 = scream_win_bgra_to_dibv5_handle(bgra, w, h);
    HGLOBAL dib = scream_win_bgra_to_dib_handle(bgra, w, h);
    free(bgra);
    UINT png_format = RegisterClipboardFormatW(L"PNG");
    HGLOBAL png_global = GlobalAlloc(GMEM_MOVEABLE, png_len);
    if (png_global != NULL) {
        void *locked = GlobalLock(png_global);
        if (locked != NULL) {
            memcpy(locked, png, png_len);
            GlobalUnlock(png_global);
        } else {
            GlobalFree(png_global);
            png_global = NULL;
        }
    }
    int ok = 0;
    if (scream_win_open_clipboard(scream_win_clipboard_owner())) {
        EmptyClipboard();
        if (png_format != 0u && png_global != NULL) {
            if (SetClipboardData(png_format, png_global) != NULL) {
                png_global = NULL;
                ok = 1;
            }
        }
        if (dibv5 != NULL) {
            if (SetClipboardData(CF_DIBV5, dibv5) != NULL) {
                dibv5 = NULL;
                if (!ok) {
                    ok = 1;
                }
            }
        }
        if (dib != NULL) {
            if (SetClipboardData(CF_DIB, dib) != NULL) {
                dib = NULL;
                if (!ok) {
                    ok = 1;
                }
            }
        }
        CloseClipboard();
    }
    if (png_global != NULL) {
        GlobalFree(png_global);
    }
    if (dibv5 != NULL) {
        GlobalFree(dibv5);
    }
    if (dib != NULL) {
        GlobalFree(dib);
    }
    return ok ? 1 : 0;
}

int32_t scream_win_set_clipboard_text(const uint8_t *text, size_t text_len) {
    if (text == NULL) {
        return 0;
    }
    uint8_t *normalized = NULL;
    const uint8_t *source = text;
    size_t source_len = text_len;
    size_t extra = 0u;
    for (size_t i = 0u; i < text_len; i++) {
        if (text[i] == '\n' && (i == 0u || text[i - 1u] != '\r')) {
            extra++;
        }
    }
    if (extra > 0u) {
        if (text_len > SIZE_MAX - extra) {
            return 0;
        }
        normalized = (uint8_t *)malloc(text_len + extra);
        if (normalized == NULL) {
            return 0;
        }
        size_t pos = 0u;
        for (size_t i = 0u; i < text_len; i++) {
            if (text[i] == '\n' && (i == 0u || text[i - 1u] != '\r')) {
                normalized[pos++] = '\r';
            }
            normalized[pos++] = text[i];
        }
        source = normalized;
        source_len = pos;
    }
    wchar_t *wide = NULL;
    size_t wide_len = 0u;
    if (source_len == 0u) {
        wide = (wchar_t *)malloc(sizeof(wchar_t));
        if (wide == NULL) {
            free(normalized);
            return 0;
        }
        wide[0] = L'\0';
    } else {
        wide = scream_win_utf8_to_wide(source, source_len, &wide_len);
        if (wide == NULL) {
            free(normalized);
            return 0;
        }
    }
    free(normalized);
    size_t chars = wide_len;
    HGLOBAL global = GlobalAlloc(GMEM_MOVEABLE, (chars + 1u) * sizeof(wchar_t));
    if (global == NULL) {
        free(wide);
        return 0;
    }
    wchar_t *dst = (wchar_t *)GlobalLock(global);
    if (dst == NULL) {
        GlobalFree(global);
        free(wide);
        return 0;
    }
    memcpy(dst, wide, chars * sizeof(wchar_t));
    dst[chars] = L'\0';
    GlobalUnlock(global);
    free(wide);
    int ok = 0;
    if (scream_win_open_clipboard(scream_win_clipboard_owner())) {
        EmptyClipboard();
        if (SetClipboardData(CF_UNICODETEXT, global) != NULL) {
            global = NULL;
            ok = 1;
        }
        CloseClipboard();
    }
    if (global != NULL) {
        GlobalFree(global);
    }
    return ok ? 1 : 0;
}

int64_t scream_win_clipboard_text(uint8_t *out, size_t out_len) {
    if (out == NULL || out_len == 0u) {
        scream_win_store_cached(&g_clipboard_text_cache, &g_clipboard_text_len, NULL, 0u);
        uint8_t *utf8 = NULL;
        size_t utf8_len = 0u;
        if (scream_win_open_clipboard(scream_win_clipboard_owner())) {
            if (IsClipboardFormatAvailable(CF_UNICODETEXT)) {
                HANDLE handle = GetClipboardData(CF_UNICODETEXT);
                if (handle != NULL) {
                    const wchar_t *wide = (const wchar_t *)GlobalLock(handle);
                    if (wide != NULL) {
                        size_t wlen = wcslen(wide);
                        if (wlen > 0u && wlen <= (size_t)INT_MAX) {
                            int64_t need = scream_win_wide_to_utf8(wide, (int)wlen, NULL, 0u);
                            if (need > 0) {
                                uint8_t *buf = (uint8_t *)malloc((size_t)need);
                                if (buf != NULL) {
                                    int64_t got = scream_win_wide_to_utf8(wide, (int)wlen, buf, (size_t)need);
                                    if (got > 0) {
                                        size_t dst = 0u;
                                        for (size_t i = 0u; i < (size_t)got; i++) {
                                            if (buf[i] == '\r' && i + 1u < (size_t)got && buf[i + 1u] == '\n') {
                                                continue;
                                            }
                                            buf[dst++] = buf[i];
                                        }
                                        utf8 = buf;
                                        utf8_len = dst;
                                    } else {
                                        free(buf);
                                    }
                                }
                            }
                        }
                        GlobalUnlock(handle);
                    }
                }
            }
            CloseClipboard();
        }
        if (utf8 == NULL || utf8_len == 0u) {
            free(utf8);
            return 0;
        }
        g_clipboard_text_cache = utf8;
        g_clipboard_text_len = utf8_len;
        return (int64_t)utf8_len;
    }
    if (g_clipboard_text_cache == NULL) {
        return 0;
    }
    return scream_win_take_cached(&g_clipboard_text_cache, &g_clipboard_text_len, out, out_len);
}

int64_t scream_win_choose_image(uint8_t *out, size_t out_len) {
    if (out == NULL || out_len == 0u) {
        scream_win_store_cached(&g_choose_image_cache, &g_choose_image_len, NULL, 0u);
        wchar_t file[4096];
        file[0] = L'\0';
        OPENFILENAMEW ofn;
        memset(&ofn, 0, sizeof(ofn));
        ofn.lStructSize = sizeof(ofn);
        ofn.hwndOwner = scream_win_main_hwnd();
        ofn.lpstrFilter = L"Images (*.png;*.jpg;*.jpeg;*.webp;*.bmp;*.gif)\0*.png;*.jpg;*.jpeg;*.webp;*.bmp;*.gif\0All files (*.*)\0*.*\0\0";
        ofn.lpstrFile = file;
        ofn.nMaxFile = 4096;
        ofn.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR;
        if (GetOpenFileNameW(&ofn)) {
            int len = (int)wcslen(file);
            if (len > 0) {
                int64_t need = scream_win_wide_to_utf8(file, len, NULL, 0u);
                if (need > 0) {
                    uint8_t *buffer = (uint8_t *)malloc((size_t)need);
                    if (buffer != NULL) {
                        scream_win_wide_to_utf8(file, len, buffer, (size_t)need);
                        scream_win_store_cached(&g_choose_image_cache, &g_choose_image_len, buffer, (size_t)need);
                        free(buffer);
                    }
                }
            }
        }
        return (int64_t)g_choose_image_len;
    }
    if (g_choose_image_cache == NULL) {
        return 0;
    }
    return scream_win_take_cached(&g_choose_image_cache, &g_choose_image_len, out, out_len);
}

int64_t scream_win_choose_save_path(const uint8_t *name, size_t name_len, uint8_t *out, size_t out_len) {
    if (out == NULL || out_len == 0u) {
        scream_win_store_cached(&g_choose_save_cache, &g_choose_save_len, NULL, 0u);
        wchar_t file[4096];
        file[0] = L'\0';
        if (name != NULL && name_len > 0u) {
            size_t wide_len = 0u;
            wchar_t *wide_name = scream_win_utf8_to_wide(name, name_len, &wide_len);
            if (wide_name != NULL) {
                size_t copy_len = wide_len > 4095u ? 4095u : wide_len;
                memcpy(file, wide_name, copy_len * sizeof(wchar_t));
                file[copy_len] = L'\0';
                free(wide_name);
            }
        }
        DWORD filter_index = 1u;
        if (scream_win_wide_ends_with_ci(file, L".jpg") || scream_win_wide_ends_with_ci(file, L".jpeg")) {
            filter_index = 2u;
        } else if (scream_win_wide_ends_with_ci(file, L".webp")) {
            filter_index = 3u;
        }
        wchar_t pictures[MAX_PATH];
        const wchar_t *initial_dir = NULL;
        if (SUCCEEDED(SHGetFolderPathW(NULL, CSIDL_MYPICTURES, NULL, 0u, pictures))) {
            initial_dir = pictures;
        }
        OPENFILENAMEW ofn;
        memset(&ofn, 0, sizeof(ofn));
        ofn.lStructSize = sizeof(ofn);
        ofn.hwndOwner = scream_win_main_hwnd();
        ofn.lpstrFilter = L"PNG image (*.png)\0*.png\0JPEG image (*.jpg;*.jpeg)\0*.jpg;*.jpeg\0WebP image (*.webp)\0*.webp\0All files (*.*)\0*.*\0\0";
        ofn.lpstrFile = file;
        ofn.nMaxFile = 4096;
        ofn.lpstrInitialDir = initial_dir;
        ofn.nFilterIndex = filter_index;
        ofn.lpstrDefExt = NULL;
        ofn.Flags = OFN_OVERWRITEPROMPT | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR;
        if (GetSaveFileNameW(&ofn)) {
            if (!scream_win_path_has_extension(file)) {
                const wchar_t *ext = L".png";
                if (ofn.nFilterIndex == 2u) {
                    ext = L".jpg";
                } else if (ofn.nFilterIndex == 3u) {
                    ext = L".webp";
                }
                size_t len = wcslen(file);
                size_t ext_len = wcslen(ext);
                if (len + ext_len < 4096u) {
                    memcpy(file + len, ext, (ext_len + 1u) * sizeof(wchar_t));
                }
            }
            int len = (int)wcslen(file);
            if (len > 0) {
                int64_t need = scream_win_wide_to_utf8(file, len, NULL, 0u);
                if (need > 0) {
                    uint8_t *buffer = (uint8_t *)malloc((size_t)need);
                    if (buffer != NULL) {
                        scream_win_wide_to_utf8(file, len, buffer, (size_t)need);
                        scream_win_store_cached(&g_choose_save_cache, &g_choose_save_len, buffer, (size_t)need);
                        free(buffer);
                    }
                }
            }
        }
        return (int64_t)g_choose_save_len;
    }
    if (g_choose_save_cache == NULL) {
        return 0;
    }
    return scream_win_take_cached(&g_choose_save_cache, &g_choose_save_len, out, out_len);
}

int32_t scream_win_play_capture_sound(void) {
    wchar_t root[MAX_PATH];
    wchar_t path[MAX_PATH];
    DWORD n = GetEnvironmentVariableW(L"SystemRoot", root, MAX_PATH);
    if (n > 0u && n < MAX_PATH) {
        const wchar_t *suffix = L"\\Media\\Windows Snap.wav";
        size_t suffix_len = wcslen(suffix);
        if ((size_t)n + suffix_len + 1u <= MAX_PATH) {
            memcpy(path, root, (size_t)n * sizeof(wchar_t));
            memcpy(path + (size_t)n, suffix, suffix_len * sizeof(wchar_t));
            path[(size_t)n + suffix_len] = L'\0';
            if (PlaySoundW(path, NULL, SND_FILENAME | SND_ASYNC | SND_NODEFAULT)) {
                return 1;
            }
        }
    }
    if (PlaySoundW(L"SystemAsterisk", NULL, SND_ALIAS | SND_ASYNC | SND_NODEFAULT)) {
        return 1;
    }
    return 0;
}

uint32_t scream_win_wallpaper_color(void) {
    COLORREF color = GetSysColor(COLOR_DESKTOP);
    uint32_t r = (uint32_t)GetRValue(color);
    uint32_t g = (uint32_t)GetGValue(color);
    uint32_t b = (uint32_t)GetBValue(color);
    return (r << 24) | (g << 16) | (b << 8) | 0xFFu;
}

int64_t scream_win_working_dir(uint8_t *out, size_t out_len) {
    if (out == NULL || out_len == 0u) {
        scream_win_store_cached(&g_working_dir_cache, &g_working_dir_len, NULL, 0u);
        wchar_t buffer[4096];
        DWORD n = GetCurrentDirectoryW(4096, buffer);
        if (n == 0u || n >= 4096u) {
            return 0;
        }
        int64_t need = scream_win_wide_to_utf8(buffer, (int)n, NULL, 0u);
        if (need <= 0) {
            return 0;
        }
        uint8_t *utf8 = (uint8_t *)malloc((size_t)need);
        if (utf8 == NULL) {
            return 0;
        }
        int64_t got = scream_win_wide_to_utf8(buffer, (int)n, utf8, (size_t)need);
        if (got <= 0) {
            free(utf8);
            return 0;
        }
        scream_win_store_cached(&g_working_dir_cache, &g_working_dir_len, utf8, (size_t)got);
        free(utf8);
        return (int64_t)g_working_dir_len;
    }
    if (g_working_dir_cache == NULL) {
        return 0;
    }
    return scream_win_take_cached(&g_working_dir_cache, &g_working_dir_len, out, out_len);
}

int32_t scream_win_set_launch_at_login(int32_t enabled, int32_t dev) {
    const wchar_t *value_name = dev ? L"ScreamshotDev" : L"Screamshot";
    const wchar_t *key_path = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
    HKEY key = NULL;
    if (enabled) {
        wchar_t exe[4096];
        DWORD n = GetModuleFileNameW(NULL, exe, 4096);
        if (n == 0u || n >= 4096u) {
            return 0;
        }
        wchar_t command[4200];
        size_t exe_len = wcslen(exe);
        const wchar_t *arg = L" --background";
        size_t arg_len = wcslen(arg);
        if (exe_len + arg_len + 3u > 4200u) {
            return 0;
        }
        command[0] = L'"';
        memcpy(command + 1u, exe, exe_len * sizeof(wchar_t));
        command[exe_len + 1u] = L'"';
        memcpy(command + exe_len + 2u, arg, (arg_len + 1u) * sizeof(wchar_t));
        LONG rc = RegCreateKeyExW(HKEY_CURRENT_USER, key_path, 0u, NULL, 0u, KEY_SET_VALUE, NULL, &key, NULL);
        if (rc != ERROR_SUCCESS) {
            return 0;
        }
        DWORD bytes = (DWORD)((wcslen(command) + 1u) * sizeof(wchar_t));
        rc = RegSetValueExW(key, value_name, 0u, REG_SZ, (const BYTE *)command, bytes);
        RegCloseKey(key);
        return rc == ERROR_SUCCESS ? 1 : 0;
    }
    LONG rc = RegOpenKeyExW(HKEY_CURRENT_USER, key_path, 0u, KEY_SET_VALUE, &key);
    if (rc == ERROR_FILE_NOT_FOUND) {
        return 1;
    }
    if (rc != ERROR_SUCCESS) {
        return 0;
    }
    rc = RegDeleteValueW(key, value_name);
    RegCloseKey(key);
    if (rc == ERROR_SUCCESS || rc == ERROR_FILE_NOT_FOUND) {
        return 1;
    }
    return 0;
}
