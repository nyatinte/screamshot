#include "screamshot_win.h"

int32_t scream_win_picker_active = 0;

static const UINT SCREAM_WIN_PW_RENDERFULLCONTENT = 0x00000002u;

typedef struct {
    HBITMAP bitmap;
    HDC dc;
    void *bits;
    int width;
    int height;
    HBITMAP old_bitmap;
} ScreamWinDib;

static int scream_win_dib_init(ScreamWinDib *dib, int width, int height) {
    memset(dib, 0, sizeof(*dib));
    if (width <= 0 || height <= 0) {
        return 0;
    }
    HDC screen = GetDC(NULL);
    if (screen == NULL) {
        return 0;
    }
    dib->dc = CreateCompatibleDC(screen);
    ReleaseDC(NULL, screen);
    if (dib->dc == NULL) {
        return 0;
    }
    BITMAPINFO bmi;
    memset(&bmi, 0, sizeof(bmi));
    bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    bmi.bmiHeader.biWidth = width;
    bmi.bmiHeader.biHeight = -height;
    bmi.bmiHeader.biPlanes = 1;
    bmi.bmiHeader.biBitCount = 32;
    bmi.bmiHeader.biCompression = BI_RGB;
    dib->bitmap = CreateDIBSection(dib->dc, &bmi, DIB_RGB_COLORS, &dib->bits, NULL, 0);
    if (dib->bitmap == NULL || dib->bits == NULL) {
        if (dib->bitmap != NULL) {
            DeleteObject(dib->bitmap);
        }
        DeleteDC(dib->dc);
        memset(dib, 0, sizeof(*dib));
        return 0;
    }
    dib->width = width;
    dib->height = height;
    dib->old_bitmap = (HBITMAP)SelectObject(dib->dc, dib->bitmap);
    return 1;
}

static void scream_win_dib_free(ScreamWinDib *dib) {
    if (dib->dc != NULL) {
        if (dib->old_bitmap != NULL) {
            SelectObject(dib->dc, dib->old_bitmap);
        }
        DeleteDC(dib->dc);
    }
    if (dib->bitmap != NULL) {
        DeleteObject(dib->bitmap);
    }
    memset(dib, 0, sizeof(*dib));
}

static int scream_win_dib_capture(ScreamWinDib *dib, int left, int top, int width, int height) {
    if (!scream_win_dib_init(dib, width, height)) {
        return 0;
    }
    HDC screen = GetDC(NULL);
    if (screen == NULL) {
        scream_win_dib_free(dib);
        return 0;
    }
    BOOL ok = BitBlt(dib->dc, 0, 0, width, height, screen, left, top, SRCCOPY | CAPTUREBLT);
    ReleaseDC(NULL, screen);
    if (!ok) {
        scream_win_dib_free(dib);
        return 0;
    }
    GdiFlush();
    return 1;
}

static void scream_win_bgra_to_rgba(const uint8_t *src, uint8_t *dst, size_t pixel_count) {
    for (size_t i = 0u; i < pixel_count; i++) {
        uint8_t b = src[i * 4u + 0u];
        uint8_t g = src[i * 4u + 1u];
        uint8_t r = src[i * 4u + 2u];
        dst[i * 4u + 0u] = r;
        dst[i * 4u + 1u] = g;
        dst[i * 4u + 2u] = b;
        dst[i * 4u + 3u] = 255u;
    }
}

static int scream_win_pixel_bytes(uint32_t width, uint32_t height, size_t *out) {
    if (width == 0u || height == 0u || out == NULL) {
        return 0;
    }
    size_t w = (size_t)width;
    size_t h = (size_t)height;
    if (h > SIZE_MAX / 4u / w) {
        return 0;
    }
    *out = w * h * 4u;
    return 1;
}

typedef struct {
    uint8_t *pixels;
    int vx;
    int vy;
    int vw;
    int vh;
    uint64_t ts;
} ScreamWinPickBg;

static ScreamWinPickBg g_pick_bg;

static void scream_win_pick_bg_clear(void) {
    free(g_pick_bg.pixels);
    memset(&g_pick_bg, 0, sizeof(g_pick_bg));
}

static int scream_win_rect_value_ok(double v) {
    return isfinite(v) && v >= -1000000.0 && v <= 1000000.0 ? 1 : 0;
}

uint64_t scream_win_fullscreen_pixel_size(void) {
    scream_win_enable_dpi_awareness();
    int width = GetSystemMetrics(SM_CXVIRTUALSCREEN);
    int height = GetSystemMetrics(SM_CYVIRTUALSCREEN);
    if (width <= 0 || height <= 0) {
        return 0u;
    }
    return ((uint64_t)(uint32_t)width << 32) | (uint64_t)(uint32_t)height;
}

int32_t scream_win_capture_fullscreen(uint8_t *pixels, size_t pixels_len, uint8_t *meta, size_t meta_len) {
    scream_win_enable_dpi_awareness();
    if (meta == NULL || meta_len < 20u) {
        return 2;
    }
    scream_win_write_meta(meta, meta_len, 0u, 0u, 0, 0, 1.0);
    if (pixels == NULL) {
        return 2;
    }
    int left = GetSystemMetrics(SM_XVIRTUALSCREEN);
    int top = GetSystemMetrics(SM_YVIRTUALSCREEN);
    int width = GetSystemMetrics(SM_CXVIRTUALSCREEN);
    int height = GetSystemMetrics(SM_CYVIRTUALSCREEN);
    if (width <= 0 || height <= 0) {
        return 2;
    }
    POINT origin;
    origin.x = 0;
    origin.y = 0;
    HMONITOR primary = MonitorFromPoint(origin, MONITOR_DEFAULTTOPRIMARY);
    double scale = 1.0;
    if (primary != NULL) {
        UINT dpi_x = 96u;
        UINT dpi_y = 96u;
        if (SUCCEEDED(GetDpiForMonitor(primary, MDT_EFFECTIVE_DPI, &dpi_x, &dpi_y)) && dpi_x > 0u) {
            scale = (double)dpi_x / 96.0;
        }
    }
    scream_win_write_meta(meta, meta_len, (uint32_t)width, (uint32_t)height, 0, 0, scale);
    size_t need = 0u;
    if (!scream_win_pixel_bytes((uint32_t)width, (uint32_t)height, &need)) {
        return 2;
    }
    if (pixels_len < need) {
        return 3;
    }
    ScreamWinDib dib;
    if (!scream_win_dib_capture(&dib, left, top, width, height)) {
        return 2;
    }
    scream_win_bgra_to_rgba((const uint8_t *)dib.bits, pixels, need / 4u);
    scream_win_dib_free(&dib);
    return 0;
}

uint64_t scream_win_region_pixel_size(double x, double y, double w, double h) {
    if (!scream_win_rect_value_ok(x) || !scream_win_rect_value_ok(y) ||
        !scream_win_rect_value_ok(w) || !scream_win_rect_value_ok(h)) {
        return 0u;
    }
    if (!(w > 0.0) || !(h > 0.0)) {
        return 0u;
    }
    double pw = ceil(w);
    double ph = ceil(h);
    if (!(pw >= 1.0) || !(ph >= 1.0) || pw > 32768.0 || ph > 32768.0) {
        return 0u;
    }
    return ((uint64_t)(uint32_t)pw << 32) | (uint64_t)(uint32_t)ph;
}

static int32_t scream_win_capture_rect_common(double x, double y, double w, double h, uint8_t *pixels, size_t pixels_len, uint8_t *meta, size_t meta_len) {
    scream_win_enable_dpi_awareness();
    if (meta == NULL || meta_len < 20u) {
        return 2;
    }
    scream_win_write_meta(meta, meta_len, 0u, 0u, 0, 0, 1.0);
    if (!scream_win_rect_value_ok(x) || !scream_win_rect_value_ok(y) ||
        !scream_win_rect_value_ok(w) || !scream_win_rect_value_ok(h)) {
        return 2;
    }
    if (!(w > 0.0) || !(h > 0.0)) {
        return 2;
    }
    if (w > 32768.0 || h > 32768.0) {
        return 2;
    }
    int rw = (int)ceil(w);
    int rh = (int)ceil(h);
    if (rw <= 0 || rh <= 0) {
        return 2;
    }
    int left = (int)llround(x);
    int top = (int)llround(y);
    int vx = GetSystemMetrics(SM_XVIRTUALSCREEN);
    int vy = GetSystemMetrics(SM_YVIRTUALSCREEN);
    int vw = GetSystemMetrics(SM_CXVIRTUALSCREEN);
    int vh = GetSystemMetrics(SM_CYVIRTUALSCREEN);
    if (left + rw <= vx || top + rh <= vy || left >= vx + vw || top >= vy + vh) {
        return 2;
    }
    double scale = scream_win_monitor_scale_at(left + rw / 2, top + rh / 2);
    scream_win_write_meta(meta, meta_len, (uint32_t)rw, (uint32_t)rh, left - vx, top - vy, scale);
    size_t need = 0u;
    if (!scream_win_pixel_bytes((uint32_t)rw, (uint32_t)rh, &need)) {
        return 2;
    }
    if (pixels == NULL || pixels_len < need) {
        return 3;
    }
    int cropped = 0;
    if (g_pick_bg.pixels != NULL) {
        uint64_t now = GetTickCount64();
        if (now - g_pick_bg.ts < 2000u &&
            left >= g_pick_bg.vx && top >= g_pick_bg.vy &&
            left + rw <= g_pick_bg.vx + g_pick_bg.vw &&
            top + rh <= g_pick_bg.vy + g_pick_bg.vh) {
            int ox = left - g_pick_bg.vx;
            int oy = top - g_pick_bg.vy;
            for (int row = 0; row < rh; row++) {
                const uint8_t *src = g_pick_bg.pixels + ((size_t)(oy + row) * (size_t)g_pick_bg.vw + (size_t)ox) * 4u;
                memcpy(pixels + (size_t)row * (size_t)rw * 4u, src, (size_t)rw * 4u);
            }
            cropped = 1;
        }
        scream_win_pick_bg_clear();
    }
    if (!cropped) {
        ScreamWinDib dib;
        if (!scream_win_dib_capture(&dib, left, top, rw, rh)) {
            return 2;
        }
        scream_win_bgra_to_rgba((const uint8_t *)dib.bits, pixels, need / 4u);
        scream_win_dib_free(&dib);
    }
    return 0;
}

int32_t scream_win_capture_region(double x, double y, double w, double h, uint8_t *pixels, size_t pixels_len, uint8_t *meta, size_t meta_len) {
    return scream_win_capture_rect_common(x, y, w, h, pixels, pixels_len, meta, meta_len);
}

int32_t scream_win_capture_screen_rect(double x, double y, double w, double h, uint8_t *pixels, size_t pixels_len, uint8_t *meta, size_t meta_len) {
    return scream_win_capture_rect_common(x, y, w, h, pixels, pixels_len, meta, meta_len);
}

static int scream_win_window_frame(HWND hwnd, RECT *out) {
    RECT rect;
    if (DwmGetWindowAttribute(hwnd, DWMWA_EXTENDED_FRAME_BOUNDS, &rect, sizeof(rect)) == S_OK) {
        if (rect.right > rect.left && rect.bottom > rect.top) {
            *out = rect;
            return 1;
        }
    }
    if (GetWindowRect(hwnd, &rect)) {
        if (rect.right > rect.left && rect.bottom > rect.top) {
            *out = rect;
            return 1;
        }
    }
    return 0;
}

int32_t scream_win_capture_window(uint32_t window_id, uint8_t *pixels, size_t pixels_len, uint8_t *meta, size_t meta_len) {
    scream_win_enable_dpi_awareness();
    if (meta == NULL || meta_len < 20u) {
        return 2;
    }
    scream_win_write_meta(meta, meta_len, 0u, 0u, 0, 0, 1.0);
    HWND hwnd = (HWND)(uintptr_t)window_id;
    if (hwnd == NULL || !IsWindow(hwnd)) {
        return 2;
    }
    if (IsIconic(hwnd)) {
        return 2;
    }
    DWORD cloaked = 0u;
    if (DwmGetWindowAttribute(hwnd, DWMWA_CLOAKED, &cloaked, sizeof(cloaked)) == S_OK && cloaked != 0u) {
        return 2;
    }
    RECT full;
    if (!GetWindowRect(hwnd, &full)) {
        return 2;
    }
    int full_w = full.right - full.left;
    int full_h = full.bottom - full.top;
    if (full_w <= 0 || full_h <= 0) {
        return 2;
    }
    int ox = 0;
    int oy = 0;
    int cw = full_w;
    int ch = full_h;
    RECT ext;
    if (DwmGetWindowAttribute(hwnd, DWMWA_EXTENDED_FRAME_BOUNDS, &ext, sizeof(ext)) == S_OK) {
        if (ext.right > ext.left && ext.bottom > ext.top) {
            int x0 = ext.left - full.left;
            int y0 = ext.top - full.top;
            int x1 = ext.right - full.left;
            int y1 = ext.bottom - full.top;
            if (x0 < 0) {
                x0 = 0;
            }
            if (y0 < 0) {
                y0 = 0;
            }
            if (x1 > full_w) {
                x1 = full_w;
            }
            if (y1 > full_h) {
                y1 = full_h;
            }
            if (x1 - x0 >= 1 && y1 - y0 >= 1) {
                ox = x0;
                oy = y0;
                cw = x1 - x0;
                ch = y1 - y0;
            }
        }
    }
    double scale = scream_win_monitor_scale_at(full.left + full_w / 2, full.top + full_h / 2);
    scream_win_write_meta(meta, meta_len, (uint32_t)cw, (uint32_t)ch, 0, 0, scale);
    size_t need = 0u;
    if (!scream_win_pixel_bytes((uint32_t)cw, (uint32_t)ch, &need)) {
        return 2;
    }
    if (pixels == NULL || pixels_len < need) {
        return 3;
    }
    ScreamWinDib dib;
    if (!scream_win_dib_init(&dib, full_w, full_h)) {
        return 2;
    }
    BOOL printed = PrintWindow(hwnd, dib.dc, SCREAM_WIN_PW_RENDERFULLCONTENT);
    if (printed) {
        GdiFlush();
        const uint8_t *check = (const uint8_t *)dib.bits;
        size_t check_stride = (size_t)full_w * 4u;
        int all_black = 1;
        for (int y = 0; y < ch && all_black; y++) {
            const uint8_t *row = check + (size_t)(oy + y) * check_stride + (size_t)ox * 4u;
            for (int x = 0; x < cw; x++) {
                if (row[x * 4 + 0] != 0u || row[x * 4 + 1] != 0u || row[x * 4 + 2] != 0u) {
                    all_black = 0;
                    break;
                }
            }
        }
        if (all_black) {
            printed = FALSE;
        }
    }
    if (!printed) {
        HDC screen = GetDC(NULL);
        if (screen == NULL) {
            scream_win_dib_free(&dib);
            return 2;
        }
        printed = BitBlt(dib.dc, ox, oy, cw, ch, screen, full.left + ox, full.top + oy, SRCCOPY | CAPTUREBLT);
        ReleaseDC(NULL, screen);
    }
    if (!printed) {
        scream_win_dib_free(&dib);
        return 2;
    }
    GdiFlush();
    const uint8_t *src = (const uint8_t *)dib.bits;
    size_t src_stride = (size_t)full_w * 4u;
    for (int y = 0; y < ch; y++) {
        const uint8_t *row = src + (size_t)(oy + y) * src_stride + (size_t)ox * 4u;
        scream_win_bgra_to_rgba(row, pixels + (size_t)y * (size_t)cw * 4u, (size_t)cw);
    }
    scream_win_dib_free(&dib);
    return 0;
}

static int scream_win_scale_bgra_to_rgba(const uint8_t *bgra, int src_w, int src_h, int dst_w, int dst_h, uint8_t *out_rgba) {
    ScreamWinDib src;
    if (!scream_win_dib_init(&src, src_w, src_h)) {
        return 0;
    }
    memcpy(src.bits, bgra, (size_t)src_w * (size_t)src_h * 4u);
    ScreamWinDib dst;
    if (!scream_win_dib_init(&dst, dst_w, dst_h)) {
        scream_win_dib_free(&src);
        return 0;
    }
    SetStretchBltMode(dst.dc, HALFTONE);
    SetBrushOrgEx(dst.dc, 0, 0, NULL);
    BOOL ok = StretchBlt(dst.dc, 0, 0, dst_w, dst_h, src.dc, 0, 0, src_w, src_h, SRCCOPY);
    if (ok) {
        GdiFlush();
        scream_win_bgra_to_rgba((const uint8_t *)dst.bits, out_rgba, (size_t)dst_w * (size_t)dst_h);
    }
    scream_win_dib_free(&dst);
    scream_win_dib_free(&src);
    return ok ? 1 : 0;
}

static void scream_win_fill_desktop_color(uint8_t *pixels, size_t pixel_count) {
    COLORREF color = GetSysColor(COLOR_DESKTOP);
    uint8_t r = (uint8_t)GetRValue(color);
    uint8_t g = (uint8_t)GetGValue(color);
    uint8_t b = (uint8_t)GetBValue(color);
    for (size_t i = 0u; i < pixel_count; i++) {
        pixels[i * 4u + 0u] = r;
        pixels[i * 4u + 1u] = g;
        pixels[i * 4u + 2u] = b;
        pixels[i * 4u + 3u] = 255u;
    }
}

int32_t scream_win_capture_wallpaper(uint32_t window_id, uint8_t *pixels, size_t pixels_len, uint8_t *meta, size_t meta_len) {
    scream_win_enable_dpi_awareness();
    if (meta == NULL || meta_len < 20u) {
        return 2;
    }
    scream_win_write_meta(meta, meta_len, 0u, 0u, 0, 0, 1.0);
    HMONITOR monitor = NULL;
    HWND hwnd = (HWND)(uintptr_t)window_id;
    if (hwnd != NULL && IsWindow(hwnd)) {
        monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
    }
    if (monitor == NULL) {
        POINT cursor;
        cursor.x = 0;
        cursor.y = 0;
        GetCursorPos(&cursor);
        monitor = MonitorFromPoint(cursor, MONITOR_DEFAULTTONEAREST);
    }
    if (monitor == NULL) {
        POINT origin;
        origin.x = 0;
        origin.y = 0;
        monitor = MonitorFromPoint(origin, MONITOR_DEFAULTTONEAREST);
    }
    MONITORINFO info;
    memset(&info, 0, sizeof(info));
    info.cbSize = sizeof(info);
    if (monitor == NULL || !GetMonitorInfoW(monitor, &info)) {
        return 2;
    }
    int mw = info.rcMonitor.right - info.rcMonitor.left;
    int mh = info.rcMonitor.bottom - info.rcMonitor.top;
    if (mw <= 0 || mh <= 0) {
        return 2;
    }
    double scale = scream_win_monitor_scale_at(info.rcMonitor.left + mw / 2, info.rcMonitor.top + mh / 2);
    scream_win_write_meta(meta, meta_len, (uint32_t)mw, (uint32_t)mh, 0, 0, scale);
    size_t need = 0u;
    if (!scream_win_pixel_bytes((uint32_t)mw, (uint32_t)mh, &need)) {
        return 2;
    }
    if (pixels == NULL || pixels_len < need) {
        return 3;
    }
    int filled = 0;
    wchar_t path[MAX_PATH];
    path[0] = L'\0';
    if (SystemParametersInfoW(SPI_GETDESKWALLPAPER, MAX_PATH, path, 0) && path[0] != L'\0') {
        size_t file_len = 0u;
        uint8_t *file_bytes = scream_win_read_file_all(path, &file_len);
        if (file_bytes != NULL) {
            uint8_t *decoded = NULL;
            uint32_t dw = 0u;
            uint32_t dh = 0u;
            if (scream_win_wic_decode(file_bytes, file_len, 1, &decoded, &dw, &dh) == 0 && decoded != NULL) {
                if (dw == (uint32_t)mw && dh == (uint32_t)mh) {
                    scream_win_bgra_to_rgba(decoded, pixels, (size_t)mw * (size_t)mh);
                    filled = 1;
                } else {
                    filled = scream_win_scale_bgra_to_rgba(decoded, (int)dw, (int)dh, mw, mh, pixels);
                }
                free(decoded);
            }
            free(file_bytes);
        }
    }
    if (!filled) {
        scream_win_fill_desktop_color(pixels, need / 4u);
    }
    return 0;
}

typedef struct {
    uint8_t *data;
    size_t len;
    size_t cap;
    int failed;
} ScreamWinBuf;

static void scream_win_buf_free(ScreamWinBuf *buf) {
    free(buf->data);
    buf->data = NULL;
    buf->len = 0u;
    buf->cap = 0u;
    buf->failed = 0;
}

static int scream_win_buf_reserve(ScreamWinBuf *buf, size_t extra) {
    if (buf->failed) {
        return 0;
    }
    if (extra > SIZE_MAX - buf->len) {
        buf->failed = 1;
        return 0;
    }
    size_t need = buf->len + extra;
    if (need <= buf->cap) {
        return 1;
    }
    size_t cap = buf->cap == 0u ? 256u : buf->cap;
    while (cap < need) {
        if (cap > SIZE_MAX / 2u) {
            cap = need;
            break;
        }
        cap *= 2u;
    }
    uint8_t *next = (uint8_t *)realloc(buf->data, cap);
    if (next == NULL) {
        buf->failed = 1;
        return 0;
    }
    buf->data = next;
    buf->cap = cap;
    return 1;
}

static void scream_win_buf_append(ScreamWinBuf *buf, const void *data, size_t len) {
    if (len == 0u || !scream_win_buf_reserve(buf, len)) {
        return;
    }
    memcpy(buf->data + buf->len, data, len);
    buf->len += len;
}

static void scream_win_buf_append_ascii(ScreamWinBuf *buf, const char *text) {
    scream_win_buf_append(buf, text, strlen(text));
}

static void scream_win_buf_append_u32(ScreamWinBuf *buf, uint32_t value) {
    char tmp[16];
    int n = 0;
    if (value == 0u) {
        tmp[n++] = '0';
    } else {
        char rev[16];
        int rn = 0;
        while (value > 0u) {
            rev[rn++] = (char)('0' + (value % 10u));
            value /= 10u;
        }
        while (rn > 0) {
            tmp[n++] = rev[--rn];
        }
    }
    scream_win_buf_append(buf, tmp, (size_t)n);
}

static void scream_win_buf_append_i32(ScreamWinBuf *buf, int32_t value) {
    if (value < 0) {
        scream_win_buf_append(buf, "-", 1u);
        uint32_t magnitude = (uint32_t)(-(int64_t)value);
        scream_win_buf_append_u32(buf, magnitude);
    } else {
        scream_win_buf_append_u32(buf, (uint32_t)value);
    }
}

static void scream_win_buf_append_json_string(ScreamWinBuf *buf, const uint8_t *utf8, size_t len) {
    scream_win_buf_append(buf, "\"", 1u);
    for (size_t i = 0u; i < len; i++) {
        uint8_t c = utf8[i];
        if (c == '"' || c == '\\') {
            char esc[2];
            esc[0] = '\\';
            esc[1] = (char)c;
            scream_win_buf_append(buf, esc, 2u);
        } else if (c == '\b') {
            scream_win_buf_append(buf, "\\b", 2u);
        } else if (c == '\f') {
            scream_win_buf_append(buf, "\\f", 2u);
        } else if (c == '\n') {
            scream_win_buf_append(buf, "\\n", 2u);
        } else if (c == '\r') {
            scream_win_buf_append(buf, "\\r", 2u);
        } else if (c == '\t') {
            scream_win_buf_append(buf, "\\t", 2u);
        } else if (c < 0x20u) {
            const char hex[] = "0123456789abcdef";
            char esc[6];
            esc[0] = '\\';
            esc[1] = 'u';
            esc[2] = '0';
            esc[3] = '0';
            esc[4] = hex[(c >> 4) & 0x0fu];
            esc[5] = hex[c & 0x0fu];
            scream_win_buf_append(buf, esc, 6u);
        } else {
            scream_win_buf_append(buf, &c, 1u);
        }
    }
    scream_win_buf_append(buf, "\"", 1u);
}

typedef struct {
    uint32_t id;
    int32_t pid;
    uint8_t *app;
    size_t app_len;
    uint8_t *title;
    size_t title_len;
} ScreamWinWindowEntry;

typedef struct {
    ScreamWinWindowEntry *items;
    size_t count;
    size_t cap;
} ScreamWinWindowList;

static uint8_t *scream_win_process_app_name(DWORD pid, size_t *out_len) {
    if (out_len != NULL) {
        *out_len = 0u;
    }
    HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
    if (process == NULL) {
        return NULL;
    }
    wchar_t path[4096];
    DWORD size = 4096u;
    BOOL ok = QueryFullProcessImageNameW(process, 0u, path, &size);
    CloseHandle(process);
    if (!ok || size == 0u) {
        return NULL;
    }
    size_t start = (size_t)size;
    while (start > 0u && path[start - 1u] != L'\\' && path[start - 1u] != L'/') {
        start--;
    }
    const wchar_t *base = path + start;
    size_t base_len = (size_t)size - start;
    if (base_len >= 4u && base[base_len - 4u] == L'.') {
        wchar_t c1 = base[base_len - 3u];
        wchar_t c2 = base[base_len - 2u];
        wchar_t c3 = base[base_len - 1u];
        if ((c1 == L'e' || c1 == L'E') && (c2 == L'x' || c2 == L'X') && (c3 == L'e' || c3 == L'E')) {
            base_len -= 4u;
        }
    }
    if (base_len == 0u) {
        return NULL;
    }
    int64_t need = scream_win_wide_to_utf8(base, (int)base_len, NULL, 0u);
    if (need <= 0) {
        return NULL;
    }
    uint8_t *buffer = (uint8_t *)malloc((size_t)need);
    if (buffer == NULL) {
        return NULL;
    }
    scream_win_wide_to_utf8(base, (int)base_len, buffer, (size_t)need);
    if (out_len != NULL) {
        *out_len = (size_t)need;
    }
    return buffer;
}

static BOOL CALLBACK scream_win_enum_window_proc(HWND hwnd, LPARAM lparam) {
    ScreamWinWindowList *list = (ScreamWinWindowList *)lparam;
    if (list->count >= 512u) {
        return FALSE;
    }
    if (!IsWindowVisible(hwnd) || IsIconic(hwnd)) {
        return TRUE;
    }
    LONG_PTR ex_style = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
    if ((ex_style & WS_EX_TOOLWINDOW) != 0) {
        return TRUE;
    }
    DWORD cloaked = 0u;
    if (DwmGetWindowAttribute(hwnd, DWMWA_CLOAKED, &cloaked, sizeof(cloaked)) == S_OK && cloaked != 0u) {
        return TRUE;
    }
    RECT rect;
    if (!GetWindowRect(hwnd, &rect)) {
        return TRUE;
    }
    if (rect.right <= rect.left || rect.bottom <= rect.top) {
        return TRUE;
    }
    DWORD pid = 0u;
    GetWindowThreadProcessId(hwnd, &pid);
    if (pid == 0u) {
        return TRUE;
    }
    size_t app_len = 0u;
    uint8_t *app = scream_win_process_app_name(pid, &app_len);
    if (app == NULL || app_len == 0u) {
        free(app);
        return TRUE;
    }
    int title_chars = GetWindowTextLengthW(hwnd);
    if (title_chars < 0) {
        title_chars = 0;
    }
    wchar_t *title_wide = (wchar_t *)malloc(((size_t)title_chars + 1u) * sizeof(wchar_t));
    int title_got = 0;
    if (title_wide != NULL) {
        title_got = GetWindowTextW(hwnd, title_wide, title_chars + 1);
        if (title_got < 0) {
            title_got = 0;
        }
    }
    uint8_t *title = NULL;
    size_t title_len = 0u;
    if (title_wide != NULL && title_got > 0) {
        int64_t title_need = scream_win_wide_to_utf8(title_wide, title_got, NULL, 0u);
        if (title_need > 0) {
            title = (uint8_t *)malloc((size_t)title_need);
            if (title != NULL) {
                scream_win_wide_to_utf8(title_wide, title_got, title, (size_t)title_need);
                title_len = (size_t)title_need;
            }
        }
    }
    free(title_wide);
    if (list->count == list->cap) {
        size_t cap = list->cap == 0u ? 64u : list->cap * 2u;
        ScreamWinWindowEntry *next = (ScreamWinWindowEntry *)realloc(list->items, cap * sizeof(ScreamWinWindowEntry));
        if (next == NULL) {
            free(app);
            free(title);
            return FALSE;
        }
        list->items = next;
        list->cap = cap;
    }
    ScreamWinWindowEntry *entry = &list->items[list->count];
    entry->id = (uint32_t)(uintptr_t)hwnd;
    entry->pid = (int32_t)pid;
    entry->app = app;
    entry->app_len = app_len;
    entry->title = title;
    entry->title_len = title_len;
    list->count++;
    return TRUE;
}

static uint8_t *g_windows_json_cache = NULL;
static size_t g_windows_json_len = 0u;

static uint8_t *scream_win_build_windows_json(size_t *out_len) {
    if (out_len != NULL) {
        *out_len = 0u;
    }
    ScreamWinWindowList list;
    memset(&list, 0, sizeof(list));
    EnumWindows(scream_win_enum_window_proc, (LPARAM)&list);
    ScreamWinBuf buf;
    memset(&buf, 0, sizeof(buf));
    scream_win_buf_append_ascii(&buf, "[");
    for (size_t i = 0u; i < list.count; i++) {
        ScreamWinWindowEntry *entry = &list.items[i];
        if (i > 0u) {
            scream_win_buf_append_ascii(&buf, ",");
        }
        scream_win_buf_append_ascii(&buf, "{\"id\":");
        scream_win_buf_append_u32(&buf, entry->id);
        scream_win_buf_append_ascii(&buf, ",\"pid\":");
        scream_win_buf_append_i32(&buf, entry->pid);
        scream_win_buf_append_ascii(&buf, ",\"app\":");
        scream_win_buf_append_json_string(&buf, entry->app, entry->app_len);
        scream_win_buf_append_ascii(&buf, ",\"title\":");
        scream_win_buf_append_json_string(&buf, entry->title, entry->title_len);
        scream_win_buf_append_ascii(&buf, "}");
        free(entry->app);
        free(entry->title);
    }
    free(list.items);
    scream_win_buf_append_ascii(&buf, "]");
    if (buf.failed) {
        scream_win_buf_free(&buf);
        return NULL;
    }
    if (out_len != NULL) {
        *out_len = buf.len;
    }
    return buf.data;
}

int64_t scream_win_list_windows(uint8_t *out, size_t out_len) {
    if (g_windows_json_cache == NULL) {
        size_t len = 0u;
        uint8_t *json = scream_win_build_windows_json(&len);
        if (json == NULL || len == 0u) {
            free(json);
            return -1;
        }
        g_windows_json_cache = json;
        g_windows_json_len = len;
    }
    size_t need = g_windows_json_len;
    if (out == NULL || out_len < need) {
        return (int64_t)need;
    }
    memcpy(out, g_windows_json_cache, need);
    free(g_windows_json_cache);
    g_windows_json_cache = NULL;
    g_windows_json_len = 0u;
    return (int64_t)need;
}

typedef struct {
    HWND skip;
    POINT point;
    HWND found;
    RECT rect;
    uint32_t id;
} ScreamWinHit;

static int scream_win_is_desktop_class(HWND hwnd) {
    wchar_t name[64];
    int n = GetClassNameW(hwnd, name, 64);
    if (n <= 0) {
        return 0;
    }
    if (wcscmp(name, L"Progman") == 0 ||
        wcscmp(name, L"WorkerW") == 0 ||
        wcscmp(name, L"Shell_TrayWnd") == 0 ||
        wcscmp(name, L"Shell_SecondaryTrayWnd") == 0 ||
        wcscmp(name, L"NotifyIconOverflowWindow") == 0 ||
        wcscmp(name, L"Windows.UI.Core.CoreWindow") == 0 ||
        wcscmp(name, L"EdgeUiInputTopWndClass") == 0 ||
        wcscmp(name, L"Xaml_WindowedPopupClass") == 0 ||
        wcscmp(name, L"Ghost") == 0) {
        return 1;
    }
    return 0;
}

static BOOL CALLBACK scream_win_hit_window_proc(HWND hwnd, LPARAM lparam) {
    ScreamWinHit *hit = (ScreamWinHit *)lparam;
    if (hwnd == hit->skip) {
        return TRUE;
    }
    DWORD pid = 0u;
    GetWindowThreadProcessId(hwnd, &pid);
    if (pid == GetCurrentProcessId()) {
        return TRUE;
    }
    if (GetAncestor(hwnd, GA_ROOT) != hwnd) {
        return TRUE;
    }
    if (!IsWindowVisible(hwnd) || IsIconic(hwnd)) {
        return TRUE;
    }
    LONG_PTR ex_style = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
    if ((ex_style & (WS_EX_TOOLWINDOW | WS_EX_TRANSPARENT)) != 0) {
        return TRUE;
    }
    if ((ex_style & WS_EX_LAYERED) != 0) {
        BYTE alpha = 255u;
        DWORD flags = 0u;
        if (GetLayeredWindowAttributes(hwnd, NULL, &alpha, &flags) && (flags & LWA_ALPHA) != 0u && alpha == 0u) {
            return TRUE;
        }
    }
    DWORD cloaked = 0u;
    if (DwmGetWindowAttribute(hwnd, DWMWA_CLOAKED, &cloaked, sizeof(cloaked)) == S_OK && cloaked != 0u) {
        return TRUE;
    }
    if (scream_win_is_desktop_class(hwnd)) {
        return TRUE;
    }
    RECT rect;
    if (!scream_win_window_frame(hwnd, &rect)) {
        return TRUE;
    }
    if (rect.right - rect.left < 20 || rect.bottom - rect.top < 20) {
        return TRUE;
    }
    if (hit->point.x < rect.left || hit->point.x >= rect.right || hit->point.y < rect.top || hit->point.y >= rect.bottom) {
        return TRUE;
    }
    hit->found = hwnd;
    hit->rect = rect;
    hit->id = (uint32_t)(uintptr_t)hwnd;
    return FALSE;
}

static int scream_win_window_at_point(int x, int y, HWND skip, RECT *out_rect, uint32_t *out_id) {
    ScreamWinHit hit;
    memset(&hit, 0, sizeof(hit));
    hit.skip = skip;
    hit.point.x = x;
    hit.point.y = y;
    EnumWindows(scream_win_hit_window_proc, (LPARAM)&hit);
    if (hit.found == NULL) {
        return 0;
    }
    if (out_rect != NULL) {
        *out_rect = hit.rect;
    }
    if (out_id != NULL) {
        *out_id = hit.id;
    }
    return 1;
}

typedef struct {
    HWND hwnd;
    ScreamWinDib background;
    ScreamWinDib dark_bg;
    ScreamWinDib canvas;
    int vx;
    int vy;
    int vw;
    int vh;
    int mode;
    int dragging;
    int has_selection;
    int confirmed;
    int cancelled;
    int active;
    HWND hover_window;
    int sel_x;
    int sel_y;
    int sel_w;
    int sel_h;
    int start_x;
    int start_y;
    uint32_t sel_window;
    HFONT font;
    HFONT hint_font;
} ScreamWinPicker;

static ScreamWinPicker g_picker;
static int g_picker_class_registered = 0;

static void scream_win_pick_bg_store(void) {
    scream_win_pick_bg_clear();
    if (g_picker.background.bits == NULL) {
        return;
    }
    size_t need = 0u;
    if (!scream_win_pixel_bytes((uint32_t)g_picker.vw, (uint32_t)g_picker.vh, &need)) {
        return;
    }
    uint8_t *copy = (uint8_t *)malloc(need);
    if (copy == NULL) {
        return;
    }
    scream_win_bgra_to_rgba((const uint8_t *)g_picker.background.bits, copy, need / 4u);
    g_pick_bg.pixels = copy;
    g_pick_bg.vx = g_picker.vx;
    g_pick_bg.vy = g_picker.vy;
    g_pick_bg.vw = g_picker.vw;
    g_pick_bg.vh = g_picker.vh;
    g_pick_bg.ts = GetTickCount64();
}

static void scream_win_darken_dib(const ScreamWinDib *src, ScreamWinDib *dst) {
    int w = src->width;
    int h = src->height;
    const uint8_t *s = (const uint8_t *)src->bits;
    uint8_t *d = (uint8_t *)dst->bits;
    for (int y = 0; y < h; y++) {
        const uint8_t *srow = s + (size_t)y * (size_t)w * 4u;
        uint8_t *drow = d + (size_t)y * (size_t)w * 4u;
        for (int x = 0; x < w; x++) {
            drow[x * 4 + 0] = (uint8_t)((srow[x * 4 + 0] * 148u) / 255u);
            drow[x * 4 + 1] = (uint8_t)((srow[x * 4 + 1] * 148u) / 255u);
            drow[x * 4 + 2] = (uint8_t)((srow[x * 4 + 2] * 148u) / 255u);
            drow[x * 4 + 3] = 255u;
        }
    }
}

static int scream_win_clamp(int value, int low, int high) {
    if (value < low) {
        return low;
    }
    if (value > high) {
        return high;
    }
    return value;
}

static void scream_win_picker_refresh_hover(ScreamWinPicker *picker) {
    if (picker->mode != 1) {
        picker->sel_window = 0u;
        picker->has_selection = 0;
        picker->hover_window = NULL;
        return;
    }
    POINT cursor;
    cursor.x = picker->vx;
    cursor.y = picker->vy;
    GetCursorPos(&cursor);
    RECT rect;
    uint32_t id = 0u;
    if (scream_win_window_at_point(cursor.x, cursor.y, picker->hwnd, &rect, &id)) {
        picker->sel_x = rect.left;
        picker->sel_y = rect.top;
        picker->sel_w = rect.right - rect.left;
        picker->sel_h = rect.bottom - rect.top;
        picker->sel_window = id;
        picker->has_selection = 1;
        picker->hover_window = (HWND)(uintptr_t)id;
    } else {
        picker->sel_window = 0u;
        picker->has_selection = 0;
        picker->hover_window = NULL;
    }
}

static void scream_win_picker_update_selection(ScreamWinPicker *picker, int cx, int cy) {
    int x = scream_win_clamp(cx, picker->vx, picker->vx + picker->vw);
    int y = scream_win_clamp(cy, picker->vy, picker->vy + picker->vh);
    int dx = x - picker->start_x;
    int dy = y - picker->start_y;
    if ((GetKeyState(VK_SHIFT) & 0x8000) != 0) {
        int side = abs(dx) > abs(dy) ? abs(dx) : abs(dy);
        dx = dx >= 0 ? side : -side;
        dy = dy >= 0 ? side : -side;
    }
    int x0 = picker->start_x;
    int y0 = picker->start_y;
    int x1 = picker->start_x + dx;
    int y1 = picker->start_y + dy;
    if (x0 > x1) {
        int t = x0;
        x0 = x1;
        x1 = t;
    }
    if (y0 > y1) {
        int t = y0;
        y0 = y1;
        y1 = t;
    }
    x0 = scream_win_clamp(x0, picker->vx, picker->vx + picker->vw);
    y0 = scream_win_clamp(y0, picker->vy, picker->vy + picker->vh);
    x1 = scream_win_clamp(x1, picker->vx, picker->vx + picker->vw);
    y1 = scream_win_clamp(y1, picker->vy, picker->vy + picker->vh);
    picker->sel_x = x0;
    picker->sel_y = y0;
    picker->sel_w = x1 - x0;
    picker->sel_h = y1 - y0;
    picker->has_selection = picker->sel_w >= 1 && picker->sel_h >= 1;
}

static void scream_win_picker_paint(ScreamWinPicker *picker) {
    PAINTSTRUCT ps;
    HDC dc = BeginPaint(picker->hwnd, &ps);
    if (dc == NULL) {
        return;
    }
    int w = picker->vw;
    int h = picker->vh;
    int has = picker->has_selection && picker->sel_w > 0 && picker->sel_h > 0;
    int rx0 = 0;
    int ry0 = 0;
    int rx1 = 0;
    int ry1 = 0;
    if (has) {
        rx0 = picker->sel_x - picker->vx;
        ry0 = picker->sel_y - picker->vy;
        rx1 = rx0 + picker->sel_w;
        ry1 = ry0 + picker->sel_h;
        rx0 = scream_win_clamp(rx0, 0, w);
        ry0 = scream_win_clamp(ry0, 0, h);
        rx1 = scream_win_clamp(rx1, 0, w);
        ry1 = scream_win_clamp(ry1, 0, h);
        if (rx1 <= rx0 || ry1 <= ry0) {
            has = 0;
        }
    }
    HDC cdc = picker->canvas.dc;
    BitBlt(cdc, 0, 0, w, h, picker->dark_bg.dc, 0, 0, SRCCOPY);
    if (has) {
        BitBlt(cdc, rx0, ry0, rx1 - rx0, ry1 - ry0, picker->background.dc, rx0, ry0, SRCCOPY);
        HPEN pen = CreatePen(PS_SOLID, 2, RGB(64, 217, 255));
        HGDIOBJ old_pen = SelectObject(cdc, pen);
        HGDIOBJ old_brush = SelectObject(cdc, GetStockObject(NULL_BRUSH));
        Rectangle(cdc, rx0, ry0, rx1, ry1);
        SelectObject(cdc, old_brush);
        SelectObject(cdc, old_pen);
        DeleteObject(pen);
        HBRUSH white = CreateSolidBrush(RGB(255, 255, 255));
        int corners[4][2];
        corners[0][0] = rx0;
        corners[0][1] = ry0;
        corners[1][0] = rx1;
        corners[1][1] = ry0;
        corners[2][0] = rx0;
        corners[2][1] = ry1;
        corners[3][0] = rx1;
        corners[3][1] = ry1;
        for (int i = 0; i < 4; i++) {
            RECT handle;
            handle.left = corners[i][0] - 5;
            handle.top = corners[i][1] - 5;
            handle.right = corners[i][0] + 5;
            handle.bottom = corners[i][1] + 5;
            FillRect(cdc, &handle, white);
        }
        DeleteObject(white);
        wchar_t label[64];
        wsprintfW(label, L"%u \u00d7 %u px", (unsigned)picker->sel_w, (unsigned)picker->sel_h);
        HGDIOBJ old_font = SelectObject(cdc, picker->font);
        SetBkMode(cdc, TRANSPARENT);
        SetTextColor(cdc, RGB(255, 255, 255));
        SIZE label_size;
        GetTextExtentPoint32W(cdc, label, (int)wcslen(label), &label_size);
        int label_w = label_size.cx + 12;
        int label_h = label_size.cy + 8;
        int max_label_x = w - label_w;
        int max_label_y = h - label_h;
        if (max_label_x < 0) {
            max_label_x = 0;
        }
        if (max_label_y < 0) {
            max_label_y = 0;
        }
        int box_x = scream_win_clamp(rx0 + 10 - 6, 0, max_label_x);
        int box_y = scream_win_clamp(ry0 + 10 - 4, 0, max_label_y);
        RECT label_bg;
        label_bg.left = box_x;
        label_bg.top = box_y;
        label_bg.right = box_x + label_w;
        label_bg.bottom = box_y + label_h;
        HBRUSH dark = CreateSolidBrush(RGB(13, 18, 26));
        FillRect(cdc, &label_bg, dark);
        DeleteObject(dark);
        TextOutW(cdc, box_x + 6, box_y + 4, label, (int)wcslen(label));
        SelectObject(cdc, old_font);
    }
    const wchar_t *hint = picker->mode == 1
        ? L"クリックでウインドウを撮影  ·  Space: 範囲選択に戻る  ·  Esc: キャンセル"
        : L"ドラッグして離すと撮影  ·  Space: ウインドウを選択  ·  Esc: キャンセル  ·  Shift: 正方形  ·  矢印: 移動  ·  Ctrl+矢印: リサイズ  ·  Ctrl+A: 全画面撮影";
    HGDIOBJ old_hint_font = SelectObject(cdc, picker->hint_font);
    SetBkMode(cdc, TRANSPARENT);
    SetTextColor(cdc, RGB(255, 255, 255));
    SIZE hint_size;
    GetTextExtentPoint32W(cdc, hint, (int)wcslen(hint), &hint_size);
    int mon_left = 0;
    int mon_w = w;
    int mon_bottom = h;
    POINT hint_pt;
    hint_pt.x = picker->vx;
    hint_pt.y = picker->vy;
    GetCursorPos(&hint_pt);
    HMONITOR mon = MonitorFromPoint(hint_pt, MONITOR_DEFAULTTONEAREST);
    MONITORINFO mi;
    memset(&mi, 0, sizeof(mi));
    mi.cbSize = sizeof(mi);
    if (mon != NULL && GetMonitorInfoW(mon, &mi)) {
        mon_left = mi.rcMonitor.left - picker->vx;
        mon_w = mi.rcMonitor.right - mi.rcMonitor.left;
        mon_bottom = mi.rcMonitor.bottom - picker->vy;
    }
    int hx = scream_win_clamp(mon_left + (mon_w - hint_size.cx) / 2, 16, w - hint_size.cx - 16 > 16 ? w - hint_size.cx - 16 : 16);
    int hy = scream_win_clamp(mon_bottom - 60, 16, h - hint_size.cy - 16 > 16 ? h - hint_size.cy - 16 : 16);
    RECT hint_bg;
    hint_bg.left = hx - 12;
    hint_bg.top = hy - 6;
    hint_bg.right = hx + hint_size.cx + 12;
    hint_bg.bottom = hy + hint_size.cy + 6;
    HBRUSH hint_dark = CreateSolidBrush(RGB(13, 18, 26));
    FillRect(cdc, &hint_bg, hint_dark);
    DeleteObject(hint_dark);
    TextOutW(cdc, hx, hy, hint, (int)wcslen(hint));
    SelectObject(cdc, old_hint_font);
    BitBlt(dc, 0, 0, w, h, cdc, 0, 0, SRCCOPY);
    EndPaint(picker->hwnd, &ps);
}

static void scream_win_picker_cursor_virtual(ScreamWinPicker *picker, int *out_x, int *out_y) {
    POINT cursor;
    cursor.x = picker->vx;
    cursor.y = picker->vy;
    GetCursorPos(&cursor);
    *out_x = cursor.x;
    *out_y = cursor.y;
}

static LRESULT CALLBACK scream_win_picker_proc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
    ScreamWinPicker *picker = &g_picker;
    switch (message) {
        case WM_PAINT:
            scream_win_picker_paint(picker);
            return 0;
        case WM_ERASEBKGND:
            return 1;
        case WM_SETCURSOR:
            SetCursor(LoadCursorW(NULL, picker->mode == 1 ? IDC_HAND : IDC_CROSS));
            return TRUE;
        case WM_MOUSEMOVE: {
            if (!picker->active) {
                break;
            }
            int cx = 0;
            int cy = 0;
            scream_win_picker_cursor_virtual(picker, &cx, &cy);
            int hover_changed = 0;
            if (picker->mode == 0 && picker->dragging) {
                scream_win_picker_update_selection(picker, cx, cy);
            } else if (picker->mode == 1) {
                HWND previous_hover = picker->hover_window;
                scream_win_picker_refresh_hover(picker);
                hover_changed = picker->hover_window != previous_hover;
            }
            if (picker->dragging || hover_changed) {
                InvalidateRect(hwnd, NULL, FALSE);
            }
            return 0;
        }
        case WM_LBUTTONDOWN: {
            if (!picker->active) {
                break;
            }
            int cx = 0;
            int cy = 0;
            scream_win_picker_cursor_virtual(picker, &cx, &cy);
            if (picker->mode == 1) {
                RECT rect;
                uint32_t id = 0u;
                if (scream_win_window_at_point(cx, cy, picker->hwnd, &rect, &id)) {
                    picker->sel_x = rect.left;
                    picker->sel_y = rect.top;
                    picker->sel_w = rect.right - rect.left;
                    picker->sel_h = rect.bottom - rect.top;
                    picker->sel_window = id;
                    picker->has_selection = 1;
                    picker->confirmed = 1;
                    picker->active = 0;
                } else {
                    MessageBeep(0u);
                }
                return 0;
            }
            int x = scream_win_clamp(cx, picker->vx, picker->vx + picker->vw);
            int y = scream_win_clamp(cy, picker->vy, picker->vy + picker->vh);
            picker->start_x = x;
            picker->start_y = y;
            picker->sel_x = x;
            picker->sel_y = y;
            picker->sel_w = 0;
            picker->sel_h = 0;
            picker->sel_window = 0u;
            picker->has_selection = 0;
            picker->dragging = 1;
            SetCapture(hwnd);
            return 0;
        }
        case WM_LBUTTONUP: {
            if (!picker->active || picker->mode != 0) {
                break;
            }
            if (picker->dragging) {
                int cx = 0;
                int cy = 0;
                scream_win_picker_cursor_virtual(picker, &cx, &cy);
                scream_win_picker_update_selection(picker, cx, cy);
                ReleaseCapture();
            }
            picker->dragging = 0;
            if (picker->has_selection && picker->sel_w >= 4 && picker->sel_h >= 4) {
                picker->confirmed = 1;
                picker->active = 0;
            } else {
                picker->has_selection = 0;
                InvalidateRect(hwnd, NULL, FALSE);
            }
            return 0;
        }
        case WM_RBUTTONDOWN: {
            picker->cancelled = 1;
            picker->active = 0;
            return 0;
        }
        case WM_CAPTURECHANGED: {
            picker->dragging = 0;
            return 0;
        }
        case WM_KEYDOWN: {
            if (!picker->active) {
                break;
            }
            if (wparam == VK_ESCAPE) {
                picker->cancelled = 1;
                picker->active = 0;
                return 0;
            }
            if (wparam == VK_SPACE) {
                picker->mode = picker->mode == 1 ? 0 : 1;
                picker->dragging = 0;
                picker->has_selection = 0;
                picker->confirmed = 0;
                picker->sel_window = 0u;
                scream_win_picker_refresh_hover(picker);
                InvalidateRect(hwnd, NULL, FALSE);
                return 0;
            }
            if (wparam == 'A' && (GetKeyState(VK_CONTROL) & 0x8000) != 0) {
                picker->mode = 0;
                picker->sel_x = picker->vx;
                picker->sel_y = picker->vy;
                picker->sel_w = picker->vw;
                picker->sel_h = picker->vh;
                picker->sel_window = 0u;
                picker->has_selection = 1;
                picker->confirmed = 1;
                picker->active = 0;
                return 0;
            }
            if (picker->mode == 1) {
                return 0;
            }
            int arrow = 0;
            int dx = 0;
            int dy = 0;
            if (wparam == VK_LEFT) {
                dx = -1;
                arrow = 1;
            } else if (wparam == VK_RIGHT) {
                dx = 1;
                arrow = 1;
            } else if (wparam == VK_UP) {
                dy = -1;
                arrow = 1;
            } else if (wparam == VK_DOWN) {
                dy = 1;
                arrow = 1;
            }
            if (arrow && picker->has_selection && picker->sel_w > 0 && picker->sel_h > 0) {
                int step = (GetKeyState(VK_SHIFT) & 0x8000) != 0 ? 10 : 1;
                int resize = (GetKeyState(VK_CONTROL) & 0x8000) != 0;
                dx *= step;
                dy *= step;
                if (!resize) {
                    picker->sel_x += dx;
                    picker->sel_y += dy;
                    if (picker->sel_x < picker->vx) {
                        picker->sel_x = picker->vx;
                    }
                    if (picker->sel_y < picker->vy) {
                        picker->sel_y = picker->vy;
                    }
                    if (picker->sel_x + picker->sel_w > picker->vx + picker->vw) {
                        picker->sel_x = picker->vx + picker->vw - picker->sel_w;
                    }
                    if (picker->sel_y + picker->sel_h > picker->vy + picker->vh) {
                        picker->sel_y = picker->vy + picker->vh - picker->sel_h;
                    }
                } else {
                    picker->sel_w += dx;
                    picker->sel_h += dy;
                    if (picker->sel_w < 1) {
                        picker->sel_w = 1;
                    }
                    if (picker->sel_h < 1) {
                        picker->sel_h = 1;
                    }
                    if (picker->sel_x + picker->sel_w > picker->vx + picker->vw) {
                        picker->sel_w = picker->vx + picker->vw - picker->sel_x;
                    }
                    if (picker->sel_y + picker->sel_h > picker->vy + picker->vh) {
                        picker->sel_h = picker->vy + picker->vh - picker->sel_y;
                    }
                    if (picker->sel_w < 1) {
                        picker->sel_w = 1;
                    }
                    if (picker->sel_h < 1) {
                        picker->sel_h = 1;
                    }
                }
                InvalidateRect(hwnd, NULL, FALSE);
            }
            return 0;
        }
        case WM_CLOSE:
            picker->cancelled = 1;
            picker->active = 0;
            return 0;
        default:
            break;
    }
    return DefWindowProcW(hwnd, message, wparam, lparam);
}

static int scream_win_register_picker_class(void) {
    if (g_picker_class_registered) {
        return 1;
    }
    WNDCLASSEXW wc;
    memset(&wc, 0, sizeof(wc));
    wc.cbSize = sizeof(wc);
    wc.lpfnWndProc = scream_win_picker_proc;
    wc.hInstance = GetModuleHandleW(NULL);
    wc.hCursor = LoadCursorW(NULL, IDC_CROSS);
    wc.lpszClassName = L"ScreamshotWinPicker";
    if (!RegisterClassExW(&wc)) {
        if (GetLastError() != ERROR_CLASS_ALREADY_EXISTS) {
            return 0;
        }
    }
    g_picker_class_registered = 1;
    return 1;
}

static void scream_win_picker_cleanup(ScreamWinPicker *picker) {
    if (picker->font != NULL) {
        DeleteObject(picker->font);
        picker->font = NULL;
    }
    if (picker->hint_font != NULL) {
        DeleteObject(picker->hint_font);
        picker->hint_font = NULL;
    }
    scream_win_dib_free(&picker->dark_bg);
    scream_win_dib_free(&picker->canvas);
    scream_win_dib_free(&picker->background);
    picker->hwnd = NULL;
}

int32_t scream_win_pick_region(int32_t mode, uint8_t *out, size_t out_len) {
    scream_win_enable_dpi_awareness();
    if (out == NULL || out_len < 64u || (mode != 0 && mode != 1)) {
        return -1;
    }
    if (g_picker.active) {
        return 1;
    }
    scream_win_pick_bg_clear();
    int vx = GetSystemMetrics(SM_XVIRTUALSCREEN);
    int vy = GetSystemMetrics(SM_YVIRTUALSCREEN);
    int vw = GetSystemMetrics(SM_CXVIRTUALSCREEN);
    int vh = GetSystemMetrics(SM_CYVIRTUALSCREEN);
    if (vw <= 0 || vh <= 0) {
        return 2;
    }
    memset(&g_picker, 0, sizeof(g_picker));
    g_picker.vx = vx;
    g_picker.vy = vy;
    g_picker.vw = vw;
    g_picker.vh = vh;
    g_picker.mode = (int)mode;
    if (!scream_win_dib_capture(&g_picker.background, vx, vy, vw, vh)) {
        return 2;
    }
    if (!scream_win_dib_init(&g_picker.canvas, vw, vh)) {
        scream_win_dib_free(&g_picker.background);
        return 2;
    }
    if (!scream_win_dib_init(&g_picker.dark_bg, vw, vh)) {
        scream_win_picker_cleanup(&g_picker);
        return 2;
    }
    scream_win_darken_dib(&g_picker.background, &g_picker.dark_bg);
    POINT font_cursor;
    font_cursor.x = vx;
    font_cursor.y = vy;
    GetCursorPos(&font_cursor);
    double ui_scale = scream_win_monitor_scale_at(font_cursor.x, font_cursor.y);
    if (ui_scale < 0.5) {
        ui_scale = 1.0;
    }
    int label_font_height = -(int)llround(13.0 * ui_scale);
    int hint_font_height = -(int)llround(14.0 * ui_scale);
    if (label_font_height > -8) {
        label_font_height = -8;
    }
    if (hint_font_height > -8) {
        hint_font_height = -8;
    }
    g_picker.font = CreateFontW(label_font_height, 0, 0, 0, 600, FALSE, FALSE, FALSE, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, ANTIALIASED_QUALITY, DEFAULT_PITCH | FF_SWISS, L"Segoe UI");
    g_picker.hint_font = CreateFontW(hint_font_height, 0, 0, 0, 500, FALSE, FALSE, FALSE, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, ANTIALIASED_QUALITY, DEFAULT_PITCH | FF_SWISS, L"Segoe UI");
    if (!scream_win_register_picker_class()) {
        scream_win_picker_cleanup(&g_picker);
        return 2;
    }
    HWND hwnd = CreateWindowExW(WS_EX_TOPMOST | WS_EX_TOOLWINDOW, L"ScreamshotWinPicker", L"", WS_POPUP, vx, vy, vw, vh, NULL, NULL, GetModuleHandleW(NULL), NULL);
    if (hwnd == NULL) {
        scream_win_picker_cleanup(&g_picker);
        return 2;
    }
    g_picker.hwnd = hwnd;
    g_picker.active = 1;
    scream_win_picker_active = 1;
    SetWindowPos(hwnd, HWND_TOPMOST, vx, vy, vw, vh, SWP_SHOWWINDOW);
    ShowWindow(hwnd, SW_SHOW);
    AllowSetForegroundWindow(ASFW_ANY);
    HWND foreground = GetForegroundWindow();
    DWORD current_tid = GetCurrentThreadId();
    DWORD foreground_tid = foreground != NULL ? GetWindowThreadProcessId(foreground, NULL) : 0u;
    int attached = 0;
    if (foreground_tid != 0u && foreground_tid != current_tid) {
        attached = AttachThreadInput(current_tid, foreground_tid, TRUE) ? 1 : 0;
    }
    SetForegroundWindow(hwnd);
    SetFocus(hwnd);
    if (attached) {
        AttachThreadInput(current_tid, foreground_tid, FALSE);
    }
    scream_win_picker_refresh_hover(&g_picker);
    InvalidateRect(hwnd, NULL, FALSE);
    UpdateWindow(hwnd);
    MSG msg;
    while (g_picker.active) {
        BOOL got = GetMessageW(&msg, NULL, 0, 0);
        if (got == 0) {
            PostQuitMessage((int)msg.wParam);
            break;
        }
        if (got < 0) {
            break;
        }
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
    g_picker.active = 0;
    scream_win_picker_active = 0;
    if (g_picker.dragging) {
        ReleaseCapture();
        g_picker.dragging = 0;
    }
    int32_t rc = 1;
    if (g_picker.confirmed && g_picker.has_selection && g_picker.sel_w > 0 && g_picker.sel_h > 0) {
        int sx = g_picker.sel_x - g_picker.vx;
        int sy = g_picker.sel_y - g_picker.vy;
        int sw = g_picker.sel_w;
        int sh = g_picker.sel_h;
        if (sx < 0) {
            sw += sx;
            sx = 0;
        }
        if (sy < 0) {
            sh += sy;
            sy = 0;
        }
        if (sx + sw > g_picker.vw) {
            sw = g_picker.vw - sx;
        }
        if (sy + sh > g_picker.vh) {
            sh = g_picker.vh - sy;
        }
        if (sw > 0 && sh > 0) {
            int32_t kind = g_picker.mode == 1 ? 1 : 0;
            scream_win_store_u32(out, (uint32_t)sx);
            scream_win_store_u32(out + 4u, (uint32_t)sy);
            scream_win_store_u32(out + 8u, (uint32_t)sw);
            scream_win_store_u32(out + 12u, (uint32_t)sh);
            scream_win_store_u32(out + 16u, (uint32_t)kind);
            scream_win_store_u32(out + 20u, g_picker.sel_window);
            scream_win_store_u32(out + 24u, (uint32_t)g_picker.vw);
            scream_win_store_u32(out + 28u, (uint32_t)g_picker.vh);
            scream_win_store_f64(out + 32u, (double)(g_picker.vx + sx));
            scream_win_store_f64(out + 40u, (double)(g_picker.vy + sy));
            scream_win_store_f64(out + 48u, (double)sw);
            scream_win_store_f64(out + 56u, (double)sh);
            rc = 0;
        }
    }
    if (rc == 0 && g_picker.mode == 0) {
        scream_win_pick_bg_store();
    }
    DestroyWindow(hwnd);
    scream_win_picker_cleanup(&g_picker);
    DwmFlush();
    return rc;
}

static int scream_win_test_mode(void) {
    const char *value = getenv("SCREAMSHOT_TEST_MODE");
    return value != NULL && strcmp(value, "1") == 0;
}

static double g_scroll_dpi_scale = 1.0;
static int g_scroll_cursor_x = 0;
static int g_scroll_cursor_y = 0;

int32_t scream_win_scroll_prepare(double x, double y) {
    scream_win_enable_dpi_awareness();
    scream_win_pick_bg_clear();
    if (scream_win_test_mode()) {
        return 1;
    }
    int px = (int)llround(x);
    int py = (int)llround(y);
    SetCursorPos(px, py);
    POINT point;
    point.x = px;
    point.y = py;
    GetCursorPos(&point);
    HWND target = WindowFromPoint(point);
    if (target != NULL) {
        HWND root = GetAncestor(target, GA_ROOT);
        if (root != NULL) {
            target = root;
        }
    }
    if (target == NULL) {
        return 1;
    }
    DWORD pid = 0u;
    GetWindowThreadProcessId(target, &pid);
    if (pid == GetCurrentProcessId()) {
        return 1;
    }
    AllowSetForegroundWindow(ASFW_ANY);
    HWND fg = GetForegroundWindow();
    DWORD cur_tid = GetCurrentThreadId();
    DWORD fg_tid = fg != NULL ? GetWindowThreadProcessId(fg, NULL) : 0u;
    int attached = 0;
    if (fg != NULL && fg_tid != 0u && fg_tid != cur_tid) {
        attached = AttachThreadInput(cur_tid, fg_tid, TRUE) ? 1 : 0;
    }
    SetForegroundWindow(target);
    BringWindowToTop(target);
    if (attached) {
        AttachThreadInput(cur_tid, fg_tid, FALSE);
    }
    UINT dpi = GetDpiForWindow(target);
    if (dpi == 0u) {
        dpi = 96u;
    }
    g_scroll_dpi_scale = (double)dpi / 96.0;
    g_scroll_cursor_x = point.x;
    g_scroll_cursor_y = point.y;
    INPUT move;
    memset(&move, 0, sizeof(move));
    move.type = INPUT_MOUSE;
    move.mi.dx = 0;
    move.mi.dy = 0;
    move.mi.mouseData = 0;
    move.mi.dwFlags = MOUSEEVENTF_MOVE;
    SendInput(1u, &move, sizeof(move));
    Sleep(60u);
    return 0;
}

int32_t scream_win_scroll_by_pixels(int32_t pixels) {
    if (pixels == 0 || scream_win_test_mode()) {
        return 1;
    }
    SetCursorPos(g_scroll_cursor_x, g_scroll_cursor_y);
    double px_per_notch = 100.0 * (g_scroll_dpi_scale > 0.5 ? g_scroll_dpi_scale : 1.0);
    int64_t scaled = (int64_t)llround((double)pixels * (double)WHEEL_DELTA / px_per_notch);
    if (pixels > 0 && scaled < WHEEL_DELTA) {
        scaled = WHEEL_DELTA;
    }
    if (pixels < 0 && scaled > -WHEEL_DELTA) {
        scaled = -WHEEL_DELTA;
    }
    INPUT input;
    memset(&input, 0, sizeof(input));
    input.type = INPUT_MOUSE;
    input.mi.dwFlags = MOUSEEVENTF_WHEEL;
    input.mi.mouseData = (DWORD)(-(int32_t)scaled);
    UINT sent = SendInput(1u, &input, sizeof(input));
    return sent == 1u ? 0 : 1;
}
