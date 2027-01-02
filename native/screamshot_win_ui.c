#include "screamshot_win.h"
#include "shared/screamshot_actions.h"
#include <imm.h>
#include <stdio.h>

extern uint64_t blood_ui_post_event(uint64_t host, uint64_t kind, uint64_t mods, int64_t a, int64_t b);
extern uint64_t blood_ui_set_visible(uint64_t host, uint64_t visible);
extern void blood_ui_set_logical_size(uint64_t host, uint32_t w_pt, uint32_t h_pt);

#define SCREAM_WM_TRAY (WM_APP + 1u)
#define SCREAM_WM_ACTION (WM_APP + 2u)
#define SCREAM_TIMER_TASKBAR 1u
#define SCREAM_TIMER_TRAY 2u
#define SCREAM_COPYDATA_URL 0x53435255u
#define SCREAM_HIDDEN_CLASS L"ScreamshotHiddenMsgWindow"
#define SCREAM_MSG_TARGET L"ScreamshotMsgTarget"
#define SCREAM_MSG_TARGET_DEV L"ScreamshotMsgTargetDev"

static const UINT SCREAM_MOD_NOREPEAT = 0x4000u;

static uint64_t g_ui_host = 0u;
static uint32_t g_min_w = 1060u;
static uint32_t g_min_h = 600u;
static HWND g_hidden_hwnd = NULL;
static char *g_pending_url = NULL;
static wchar_t g_hotkey_labels[5][64];
static uint32_t g_hotkey_vk[5];
static uint32_t g_hotkey_mods[5];
static int g_hotkey_registered[5];
static int g_tray_installed = 0;
static int g_tray_retries = 0;
static int g_taskbar_tab_synced = 0;
static int g_taskbar_retries = 0;
static int g_ui_com_ready = 0;
static int32_t g_menu_has_image = 0;
static int32_t g_menu_can_prev = 0;
static int32_t g_menu_can_next = 0;
static COLORREF g_custom_colors[16];
static uint32_t g_picked_color = 0u;
static WNDPROC g_main_orig_proc = NULL;
static HWND g_main_subclass_hwnd = NULL;
static int g_quitting = 0;
static UINT g_taskbar_created_msg = 0u;
static int g_tray_atexit_registered = 0;

typedef struct {
    UINT_PTR id;
    int32_t action;
    int used;
} ScreamWinTimer;

static ScreamWinTimer g_timers[32];
static UINT_PTR g_next_timer_id = 100u;

typedef struct ScreamPin {
    int64_t id;
    HWND hwnd;
    uint8_t *bgra;
    int width;
    int height;
    double base_scale;
    double zoom;
    int display_w;
    int display_h;
    int dragging;
    POINT drag_offset;
    int show_close;
    int hidden_by_step;
    struct ScreamPin *next;
} ScreamPin;

static ScreamPin *g_pins = NULL;
static int64_t g_pin_seq = 0;
static int g_pin_class_registered = 0;

static HHOOK g_keyboard_hook = NULL;
static HHOOK g_hotkey_fallback_hook = NULL;
static int g_fallback_down[5];
static int g_recording = 0;
static uint64_t g_record_key = 0u;
static uint64_t g_record_mods = 0u;
static uint32_t g_rec_mods = 0u;

int32_t scream_hotkey_record(int32_t enabled);
int32_t scream_is_test_mode(void);
int32_t scream_is_dev_profile(void);
static int scream_ui_tray_install(void);
static void scream_ui_close_all_pins(void);
static void scream_ui_cancel_taskbar_sync(void);
static int scream_ui_sync_taskbar_tab(HWND main);
static void scream_ui_schedule_taskbar_sync(void);
static void scream_ui_sync_fallback_hook(void);

typedef struct ScreamITaskbarList ScreamITaskbarList;

typedef struct ScreamITaskbarListVtbl {
    HRESULT (STDMETHODCALLTYPE *QueryInterface)(ScreamITaskbarList *This, REFIID riid, void **ppvObject);
    ULONG (STDMETHODCALLTYPE *AddRef)(ScreamITaskbarList *This);
    ULONG (STDMETHODCALLTYPE *Release)(ScreamITaskbarList *This);
    HRESULT (STDMETHODCALLTYPE *HrInit)(ScreamITaskbarList *This);
    HRESULT (STDMETHODCALLTYPE *AddTab)(ScreamITaskbarList *This, HWND hwnd);
    HRESULT (STDMETHODCALLTYPE *DeleteTab)(ScreamITaskbarList *This, HWND hwnd);
    HRESULT (STDMETHODCALLTYPE *ActivateTab)(ScreamITaskbarList *This, HWND hwnd);
    HRESULT (STDMETHODCALLTYPE *SetActiveAlt)(ScreamITaskbarList *This, HWND hwnd);
} ScreamITaskbarListVtbl;

struct ScreamITaskbarList {
    const ScreamITaskbarListVtbl *lpVtbl;
};

_Static_assert(offsetof(ScreamITaskbarListVtbl, HrInit) == 3u * sizeof(void *), "ITaskbarList::HrInit slot");
_Static_assert(offsetof(ScreamITaskbarListVtbl, AddTab) == 4u * sizeof(void *), "ITaskbarList::AddTab slot");
_Static_assert(offsetof(ScreamITaskbarListVtbl, DeleteTab) == 5u * sizeof(void *), "ITaskbarList::DeleteTab slot");
_Static_assert(offsetof(ScreamITaskbarListVtbl, ActivateTab) == 6u * sizeof(void *), "ITaskbarList::ActivateTab slot");

static const GUID SCREAM_CLSID_TaskbarList = {0x56fdf344u, 0xfd6du, 0x11d0u, {0x95u, 0x8au, 0x00u, 0x60u, 0x97u, 0xc9u, 0xa0u, 0x90u}};
static const GUID SCREAM_IID_ITaskbarList = {0x56fdf342u, 0xfd6du, 0x11d0u, {0x95u, 0x8au, 0x00u, 0x60u, 0x97u, 0xc9u, 0xa0u, 0x90u}};

static void scream_ui_ensure_com(void) {
    if (g_ui_com_ready) {
        return;
    }
    HRESULT hr = CoInitializeEx(NULL, COINIT_APARTMENTTHREADED);
    if (SUCCEEDED(hr) || hr == RPC_E_CHANGED_MODE) {
        g_ui_com_ready = 1;
    }
}

static void scream_ui_ensure_appwindow(HWND main) {
    if (main == NULL || !IsWindow(main)) {
        return;
    }
    LONG_PTR ex = GetWindowLongPtrW(main, GWL_EXSTYLE);
    LONG_PTR next = (ex | WS_EX_APPWINDOW) & ~(LONG_PTR)WS_EX_TOOLWINDOW;
    if (next != ex) {
        SetWindowLongPtrW(main, GWL_EXSTYLE, next);
    }
}

static void scream_ui_cancel_taskbar_sync(void) {
    g_taskbar_tab_synced = 0;
    g_taskbar_retries = 0;
    if (g_hidden_hwnd != NULL) {
        KillTimer(g_hidden_hwnd, SCREAM_TIMER_TASKBAR);
    }
}

static int scream_ui_sync_taskbar_tab(HWND main) {
    if (scream_is_test_mode() || main == NULL || !IsWindow(main) || !IsWindowVisible(main)) {
        return 0;
    }
    DWORD cloaked = 0u;
    if (DwmGetWindowAttribute(main, DWMWA_CLOAKED, &cloaked, sizeof(cloaked)) == S_OK && cloaked != 0u) {
        return 0;
    }
    scream_ui_ensure_appwindow(main);
    scream_ui_ensure_com();
    ScreamITaskbarList *tb = NULL;
    HRESULT hr = CoCreateInstance(&SCREAM_CLSID_TaskbarList, NULL, CLSCTX_INPROC_SERVER, &SCREAM_IID_ITaskbarList, (void **)&tb);
    if (SUCCEEDED(hr) && tb != NULL) {
        if (SUCCEEDED(tb->lpVtbl->HrInit(tb))) {
            tb->lpVtbl->DeleteTab(tb, main);
            tb->lpVtbl->AddTab(tb, main);
            if (GetForegroundWindow() == main) {
                tb->lpVtbl->ActivateTab(tb, main);
            }
        }
        tb->lpVtbl->Release(tb);
    }
    g_taskbar_tab_synced = 1;
    g_taskbar_retries = 0;
    if (g_hidden_hwnd != NULL) {
        KillTimer(g_hidden_hwnd, SCREAM_TIMER_TASKBAR);
    }
    return 1;
}

static void scream_ui_schedule_taskbar_sync(void) {
    if (scream_is_test_mode()) {
        return;
    }
    g_taskbar_tab_synced = 0;
    g_taskbar_retries = 0;
    HWND main = scream_win_main_hwnd();
    if (main != NULL) {
        scream_ui_ensure_appwindow(main);
        if (scream_ui_sync_taskbar_tab(main)) {
            return;
        }
    }
    if (g_hidden_hwnd != NULL) {
        SetTimer(g_hidden_hwnd, SCREAM_TIMER_TASKBAR, 50u, NULL);
    }
}

static void scream_ui_append_wide(wchar_t *dst, size_t dst_len, size_t *pos, const wchar_t *src) {
    size_t len = wcslen(src);
    if (*pos + len + 1u > dst_len) {
        len = dst_len - *pos - 1u;
    }
    memcpy(dst + *pos, src, len * sizeof(wchar_t));
    *pos += len;
    dst[*pos] = L'\0';
}

static const wchar_t *scream_ui_vk_label(uint32_t vk, wchar_t *buf, size_t buf_len) {
    (void)buf_len;
    if (vk >= 0x30u && vk <= 0x39u) {
        buf[0] = (wchar_t)vk;
        buf[1] = L'\0';
        return buf;
    }
    if (vk >= 0x41u && vk <= 0x5Au) {
        buf[0] = (wchar_t)vk;
        buf[1] = L'\0';
        return buf;
    }
    if (vk >= 0x70u && vk <= 0x87u) {
        int number = (int)(vk - 0x70u) + 1;
        buf[0] = L'F';
        if (number >= 10) {
            buf[1] = (wchar_t)(L'0' + number / 10);
            buf[2] = (wchar_t)(L'0' + number % 10);
            buf[3] = L'\0';
        } else {
            buf[1] = (wchar_t)(L'0' + number);
            buf[2] = L'\0';
        }
        return buf;
    }
    switch (vk) {
        case VK_SPACE: return L"Space";
        case VK_TAB: return L"Tab";
        case VK_RETURN: return L"Enter";
        case VK_ESCAPE: return L"Esc";
        case VK_BACK: return L"Backspace";
        case VK_DELETE: return L"Delete";
        case VK_INSERT: return L"Insert";
        case VK_HOME: return L"Home";
        case VK_END: return L"End";
        case VK_PRIOR: return L"PageUp";
        case VK_NEXT: return L"PageDown";
        case VK_LEFT: return L"Left";
        case VK_RIGHT: return L"Right";
        case VK_UP: return L"Up";
        case VK_DOWN: return L"Down";
        case VK_OEM_PLUS: return L"+";
        case VK_OEM_MINUS: return L"-";
        case VK_OEM_COMMA: return L",";
        case VK_OEM_PERIOD: return L".";
        case VK_OEM_1: return L";";
        case VK_OEM_2: return L"/";
        case VK_OEM_3: return L"`";
        case VK_OEM_4: return L"[";
        case VK_OEM_5: return L"\\";
        case VK_OEM_6: return L"]";
        case VK_OEM_7: return L"'";
        default: return L"?";
    }
}

static void scream_ui_build_hotkey_label(int slot, uint32_t key_code, uint32_t mods) {
    if (slot < 1 || slot > 4) {
        return;
    }
    wchar_t label[64];
    label[0] = L'\0';
    size_t pos = 0u;
    if ((mods & MOD_CONTROL) != 0u) {
        scream_ui_append_wide(label, 64u, &pos, L"Ctrl+");
    }
    if ((mods & MOD_SHIFT) != 0u) {
        scream_ui_append_wide(label, 64u, &pos, L"Shift+");
    }
    if ((mods & MOD_ALT) != 0u) {
        scream_ui_append_wide(label, 64u, &pos, L"Alt+");
    }
    wchar_t key_buf[16];
    const wchar_t *key_label = scream_ui_vk_label(key_code, key_buf, 16u);
    scream_ui_append_wide(label, 64u, &pos, key_label);
    memcpy(g_hotkey_labels[slot], label, (pos + 1u) * sizeof(wchar_t));
}

static void scream_ui_clear_hotkey_label(int slot) {
    if (slot >= 1 && slot <= 4) {
        g_hotkey_labels[slot][0] = L'\0';
    }
}

static void scream_ui_post_action(int32_t action) {
    if (g_ui_host != 0u) {
        (void)blood_ui_post_event(g_ui_host, 11u, 0u, (int64_t)action, 0);
    }
}

static int scream_ui_wide_contains_ci(const wchar_t *haystack, const wchar_t *needle) {
    size_t needle_len = wcslen(needle);
    if (needle_len == 0u) {
        return 1;
    }
    for (const wchar_t *p = haystack; *p != L'\0'; p++) {
        size_t i = 0u;
        while (i < needle_len && p[i] != L'\0') {
            wchar_t a = p[i];
            wchar_t b = needle[i];
            if (a >= L'A' && a <= L'Z') {
                a = (wchar_t)(a - L'A' + L'a');
            }
            if (b >= L'A' && b <= L'Z') {
                b = (wchar_t)(b - L'A' + L'a');
            }
            if (a != b) {
                break;
            }
            i++;
        }
        if (i == needle_len) {
            return 1;
        }
    }
    return 0;
}

typedef struct {
    HWND found;
    DWORD pid;
    HWND skip;
} ScreamWinFind;

static BOOL CALLBACK scream_ui_find_main_proc(HWND hwnd, LPARAM lparam) {
    ScreamWinFind *find = (ScreamWinFind *)lparam;
    if (hwnd == find->skip) {
        return TRUE;
    }
    DWORD pid = 0u;
    GetWindowThreadProcessId(hwnd, &pid);
    if (pid != find->pid) {
        return TRUE;
    }
    wchar_t title[256];
    int n = GetWindowTextW(hwnd, title, 256);
    if (n < 10) {
        return TRUE;
    }
    if (wcsncmp(title, L"Screamshot", 10) != 0) {
        return TRUE;
    }
    find->found = hwnd;
    return FALSE;
}

static HWND scream_ui_main_window(void) {
    ScreamWinFind find;
    find.found = NULL;
    find.pid = GetCurrentProcessId();
    find.skip = g_hidden_hwnd;
    EnumWindows(scream_ui_find_main_proc, (LPARAM)&find);
    return find.found;
}

HWND scream_win_main_hwnd(void) {
    if (g_main_subclass_hwnd != NULL && IsWindow(g_main_subclass_hwnd)) {
        return g_main_subclass_hwnd;
    }
    return scream_ui_main_window();
}

static LRESULT CALLBACK scream_ui_main_subclass_proc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
    if (message == WM_CLOSE) {
        if (!g_quitting) {
            scream_ui_cancel_taskbar_sync();
            if (g_ui_host != 0u) {
                blood_ui_set_visible(g_ui_host, 0u);
            } else {
                ShowWindow(hwnd, SW_HIDE);
            }
            scream_ui_post_action(SCREAM_ACTION_HIDE_TO_LAUNCHER);
            return 0;
        }
    } else if (message == WM_GETMINMAXINFO) {
        LRESULT result = g_main_orig_proc != NULL
            ? CallWindowProcW(g_main_orig_proc, hwnd, message, wparam, lparam)
            : DefWindowProcW(hwnd, message, wparam, lparam);
        MINMAXINFO *info = (MINMAXINFO *)lparam;
        if (info != NULL) {
            UINT dpi = GetDpiForWindow(hwnd);
            if (dpi == 0u) {
                dpi = 96u;
            }
            double scale = (double)dpi / 96.0;
            info->ptMinTrackSize.x = (LONG)llround((double)g_min_w * scale);
            info->ptMinTrackSize.y = (LONG)llround((double)g_min_h * scale);
        }
        return result;
    } else if (message == WM_ACTIVATE) {
        if (LOWORD(wparam) == WA_INACTIVE && g_recording) {
            scream_hotkey_record(0);
            scream_ui_post_action(SCREAM_ACTION_HOTKEY_RECORD_CANCEL);
        } else if (LOWORD(wparam) != WA_INACTIVE && !g_taskbar_tab_synced) {
            scream_ui_sync_taskbar_tab(hwnd);
        }
    } else if (message == WM_IME_SETCONTEXT) {
        lparam &= ~(LPARAM)ISC_SHOWUICOMPOSITIONWINDOW;
    } else if (message == WM_IME_COMPOSITION) {
        if ((lparam & (GCS_COMPSTR | GCS_RESULTSTR)) == 0) {
            HIMC himc = ImmGetContext(hwnd);
            if (himc != NULL) {
                LONG comp_bytes = ImmGetCompositionStringW(himc, GCS_COMPSTR, NULL, 0u);
                ImmReleaseContext(hwnd, himc);
                if (lparam == 0 ? comp_bytes == 0 : comp_bytes > 0) {
                    lparam |= GCS_COMPSTR;
                }
            }
        }
    } else if (message == WM_KEYDOWN && wparam == VK_SPACE) {
        HIMC himc = ImmGetContext(hwnd);
        int composing = 0;
        if (himc != NULL) {
            composing = ImmGetCompositionStringW(himc, GCS_COMPSTR, NULL, 0u) > 0;
            ImmReleaseContext(hwnd, himc);
        }
        if (composing) {
            MSG key_msg;
            memset(&key_msg, 0, sizeof(key_msg));
            key_msg.hwnd = hwnd;
            key_msg.message = WM_KEYDOWN;
            key_msg.wParam = wparam;
            key_msg.lParam = lparam;
            key_msg.time = GetMessageTime();
            DWORD pos = GetMessagePos();
            key_msg.pt.x = (LONG)(short)LOWORD(pos);
            key_msg.pt.y = (LONG)(short)HIWORD(pos);
            (void)TranslateMessage(&key_msg);
            return 0;
        }
    } else if ((message == WM_KEYDOWN || message == WM_SYSKEYDOWN) && !g_recording && !scream_win_picker_active && g_hotkey_fallback_hook == NULL) {
        if (((uintptr_t)lparam & ((uintptr_t)1u << 30)) == 0u) {
            uint32_t vk = (uint32_t)wparam;
            uint32_t cur_mods = 0u;
            if ((GetKeyState(VK_CONTROL) & 0x8000) != 0) {
                cur_mods |= MOD_CONTROL;
            }
            if ((GetKeyState(VK_SHIFT) & 0x8000) != 0) {
                cur_mods |= MOD_SHIFT;
            }
            if ((GetKeyState(VK_MENU) & 0x8000) != 0) {
                cur_mods |= MOD_ALT;
            }
            if ((GetKeyState(VK_LWIN) & 0x8000) != 0 || (GetKeyState(VK_RWIN) & 0x8000) != 0) {
                cur_mods |= MOD_WIN;
            }
            for (int slot = 1; slot <= 4; slot++) {
                if (!g_hotkey_registered[slot] && g_hotkey_vk[slot] == vk && g_hotkey_mods[slot] == cur_mods) {
                    scream_ui_post_action(slot);
                    return 0;
                }
            }
        }
    }
    if (g_main_orig_proc != NULL) {
        return CallWindowProcW(g_main_orig_proc, hwnd, message, wparam, lparam);
    }
    return DefWindowProcW(hwnd, message, wparam, lparam);
}

static BOOL CALLBACK scream_ui_find_thread_window_proc(HWND hwnd, LPARAM lparam) {
    HWND *out = (HWND *)lparam;
    if (hwnd == g_hidden_hwnd) {
        return TRUE;
    }
    wchar_t name[64];
    int n = GetClassNameW(hwnd, name, 64);
    if (n <= 0) {
        return TRUE;
    }
    if (wcscmp(name, L"BloodUiWindowClass") != 0) {
        return TRUE;
    }
    *out = hwnd;
    return FALSE;
}

static void scream_ui_attach_subclass(void) {
    if (g_main_subclass_hwnd != NULL && IsWindow(g_main_subclass_hwnd)) {
        return;
    }
    HWND found = NULL;
    EnumThreadWindows(GetCurrentThreadId(), scream_ui_find_thread_window_proc, (LPARAM)&found);
    if (found == NULL) {
        return;
    }
    WNDPROC previous = (WNDPROC)SetWindowLongPtrW(found, GWLP_WNDPROC, (LONG_PTR)scream_ui_main_subclass_proc);
    if (previous != NULL) {
        g_main_orig_proc = previous;
        g_main_subclass_hwnd = found;
    }
}

static void scream_ui_menu_item(HMENU menu, UINT flags, UINT_PTR id, const wchar_t *title, int hotkey_slot) {
    if (hotkey_slot >= 1 && hotkey_slot <= 4 && g_hotkey_labels[hotkey_slot][0] != L'\0') {
        wchar_t text[128];
        size_t tlen = wcslen(title);
        if (tlen > 100u) {
            tlen = 100u;
        }
        memcpy(text, title, tlen * sizeof(wchar_t));
        text[tlen] = L'\t';
        size_t llen = wcslen(g_hotkey_labels[hotkey_slot]);
        if (tlen + 1u + llen >= 128u) {
            llen = 127u - tlen - 1u;
        }
        memcpy(text + tlen + 1u, g_hotkey_labels[hotkey_slot], llen * sizeof(wchar_t));
        text[tlen + 1u + llen] = L'\0';
        AppendMenuW(menu, flags, id, text);
        return;
    }
    AppendMenuW(menu, flags, id, title);
}

static void scream_ui_show_tray_menu(void) {
    HWND hidden = g_hidden_hwnd;
    if (hidden == NULL) {
        return;
    }
    HMENU menu = CreatePopupMenu();
    if (menu == NULL) {
        return;
    }
    scream_ui_menu_item(menu, MF_STRING, SCREAM_ACTION_FULLSCREEN, L"フルスクリーン撮影", 1);
    scream_ui_menu_item(menu, MF_STRING, SCREAM_ACTION_AREA, L"範囲を撮影…", 2);
    scream_ui_menu_item(menu, MF_STRING, SCREAM_ACTION_WINDOW, L"ウインドウを撮影…", 3);
    scream_ui_menu_item(menu, MF_STRING, SCREAM_ACTION_SCROLL, L"スクロール撮影…", 4);
    AppendMenuW(menu, MF_STRING, SCREAM_ACTION_DELAYED, L"遅延撮影");
    AppendMenuW(menu, MF_STRING, SCREAM_ACTION_REPEAT, L"前回の範囲を再撮影");
    AppendMenuW(menu, MF_SEPARATOR, 0u, NULL);
    AppendMenuW(menu, MF_STRING | (g_menu_can_prev ? MF_ENABLED : MF_GRAYED), SCREAM_ACTION_PREV_CAPTURE, L"前の撮影");
    AppendMenuW(menu, MF_STRING | (g_menu_can_next ? MF_ENABLED : MF_GRAYED), SCREAM_ACTION_NEXT_CAPTURE, L"次の撮影");
    AppendMenuW(menu, MF_SEPARATOR, 0u, NULL);
    AppendMenuW(menu, MF_STRING, SCREAM_ACTION_OPEN, L"画像を開く…");
    AppendMenuW(menu, MF_STRING, SCREAM_ACTION_LOAD_CLIPBOARD, L"クリップボードから読み込む");
    AppendMenuW(menu, MF_STRING | (g_menu_has_image ? MF_ENABLED : MF_GRAYED), SCREAM_ACTION_SAVE, L"保存");
    AppendMenuW(menu, MF_STRING | (g_menu_has_image ? MF_ENABLED : MF_GRAYED), SCREAM_ACTION_SAVE_AS, L"名前を付けて保存…");
    AppendMenuW(menu, MF_STRING | (g_menu_has_image ? MF_ENABLED : MF_GRAYED), SCREAM_ACTION_COPY_IMAGE, L"画像をコピー");
    AppendMenuW(menu, MF_STRING | (g_menu_has_image ? MF_ENABLED : MF_GRAYED), SCREAM_ACTION_PIN, L"画像をピン留め");
    AppendMenuW(menu, MF_STRING | (g_menu_has_image ? MF_ENABLED : MF_GRAYED), SCREAM_ACTION_OCR, L"OCR / QR 読み取り");
    AppendMenuW(menu, MF_STRING | (g_menu_has_image ? MF_ENABLED : MF_GRAYED), SCREAM_ACTION_REMOVE_BG, L"背景を透明化");
    AppendMenuW(menu, MF_SEPARATOR, 0u, NULL);
    AppendMenuW(menu, MF_STRING, SCREAM_ACTION_SETTINGS, L"設定…");
    AppendMenuW(menu, MF_SEPARATOR, 0u, NULL);
    AppendMenuW(menu, MF_STRING, SCREAM_ACTION_QUIT, L"Screamshot を終了");
    POINT point;
    point.x = 0;
    point.y = 0;
    GetCursorPos(&point);
    SetForegroundWindow(hidden);
    UINT command = (UINT)TrackPopupMenu(menu, TPM_RIGHTBUTTON | TPM_RETURNCMD | TPM_NONOTIFY, point.x, point.y, 0, hidden, NULL);
    DestroyMenu(menu);
    PostMessageW(hidden, WM_NULL, 0u, 0u);
    if (command == 0u) {
        return;
    }
    if (command == SCREAM_ACTION_QUIT) {
        g_quitting = 1;
        HWND main_hwnd = scream_win_main_hwnd();
        if (main_hwnd != NULL) {
            PostMessageW(main_hwnd, WM_CLOSE, 0u, 0u);
        } else {
            PostQuitMessage(0);
        }
        return;
    }
    scream_ui_post_action((int32_t)command);
}

static LRESULT CALLBACK scream_ui_hidden_proc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
    if (g_taskbar_created_msg != 0u && message == g_taskbar_created_msg) {
        g_tray_installed = 0;
        g_tray_retries = 0;
        if (!scream_is_test_mode()) {
            scream_ui_tray_install();
            HWND main = scream_win_main_hwnd();
            if (main != NULL && IsWindowVisible(main)) {
                scream_ui_schedule_taskbar_sync();
            }
        }
        return 0;
    }
    switch (message) {
        case SCREAM_WM_TRAY: {
            UINT event = (UINT)LOWORD(lparam);
            if (event == WM_RBUTTONUP || event == WM_CONTEXTMENU) {
                scream_ui_show_tray_menu();
            } else if (event == WM_LBUTTONUP || event == WM_LBUTTONDBLCLK || event == NIN_SELECT) {
                scream_ui_post_action(SCREAM_ACTION_REOPEN);
            }
            return 0;
        }
        case WM_HOTKEY: {
            int slot = (int)wparam;
            if (slot >= 1 && slot <= 4 && !scream_win_picker_active) {
                scream_ui_post_action(slot);
            }
            return 0;
        }
        case WM_TIMER: {
            UINT_PTR id = (UINT_PTR)wparam;
            if (id == SCREAM_TIMER_TASKBAR) {
                HWND main = scream_win_main_hwnd();
                if (main == NULL || !IsWindowVisible(main) || scream_ui_sync_taskbar_tab(main) || ++g_taskbar_retries >= 40) {
                    KillTimer(hwnd, SCREAM_TIMER_TASKBAR);
                }
                return 0;
            }
            if (id == SCREAM_TIMER_TRAY) {
                if (g_tray_installed || scream_is_test_mode() || scream_ui_tray_install() || ++g_tray_retries >= 10) {
                    KillTimer(hwnd, SCREAM_TIMER_TRAY);
                }
                return 0;
            }
            for (int i = 0; i < 32; i++) {
                if (g_timers[i].used && g_timers[i].id == id) {
                    int32_t action = g_timers[i].action;
                    g_timers[i].used = 0;
                    KillTimer(hwnd, id);
                    scream_ui_post_action(action);
                    return 0;
                }
            }
            return 0;
        }
        case SCREAM_WM_ACTION: {
            scream_ui_post_action((int32_t)(intptr_t)wparam);
            return 0;
        }
        case WM_COPYDATA: {
            const COPYDATASTRUCT *cds = (const COPYDATASTRUCT *)lparam;
            if (cds != NULL && cds->dwData == SCREAM_COPYDATA_URL && cds->lpData != NULL && cds->cbData > 0u) {
                size_t len = (size_t)cds->cbData;
                char *copy = (char *)malloc(len + 1u);
                if (copy != NULL) {
                    memcpy(copy, cds->lpData, len);
                    copy[len] = '\0';
                    free(g_pending_url);
                    g_pending_url = copy;
                    scream_ui_post_action(SCREAM_ACTION_URL);
                }
                return TRUE;
            }
            return FALSE;
        }
        case WM_DESTROY: {
            if (g_hotkey_fallback_hook != NULL) {
                UnhookWindowsHookEx(g_hotkey_fallback_hook);
                g_hotkey_fallback_hook = NULL;
            }
            if (g_tray_installed) {
                NOTIFYICONDATAW nid;
                memset(&nid, 0, sizeof(nid));
                nid.cbSize = sizeof(nid);
                nid.hWnd = hwnd;
                nid.uID = 1u;
                Shell_NotifyIconW(NIM_DELETE, &nid);
                g_tray_installed = 0;
            }
            g_hidden_hwnd = NULL;
            return 0;
        }
        default:
            break;
    }
    return DefWindowProcW(hwnd, message, wparam, lparam);
}

static HWND scream_ui_ensure_hidden(void) {
    if (g_hidden_hwnd != NULL) {
        return g_hidden_hwnd;
    }
    if (g_taskbar_created_msg == 0u) {
        g_taskbar_created_msg = RegisterWindowMessageW(L"TaskbarCreated");
    }
    WNDCLASSEXW wc;
    memset(&wc, 0, sizeof(wc));
    wc.cbSize = sizeof(wc);
    wc.lpfnWndProc = scream_ui_hidden_proc;
    wc.hInstance = GetModuleHandleW(NULL);
    wc.lpszClassName = SCREAM_HIDDEN_CLASS;
    if (!RegisterClassExW(&wc) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) {
        return NULL;
    }
    const wchar_t *title = scream_is_dev_profile() ? SCREAM_MSG_TARGET_DEV : SCREAM_MSG_TARGET;
    g_hidden_hwnd = CreateWindowExW(0u, SCREAM_HIDDEN_CLASS, title, WS_OVERLAPPED, 0, 0, 0, 0, NULL, NULL, GetModuleHandleW(NULL), NULL);
    return g_hidden_hwnd;
}

HWND scream_win_clipboard_owner(void) {
    return scream_ui_ensure_hidden();
}

static void scream_ui_tray_cleanup(void) {
    if (g_hotkey_fallback_hook != NULL) {
        UnhookWindowsHookEx(g_hotkey_fallback_hook);
        g_hotkey_fallback_hook = NULL;
    }
    scream_ui_close_all_pins();
    if (!g_tray_installed || g_hidden_hwnd == NULL) {
        return;
    }
    NOTIFYICONDATAW nid;
    memset(&nid, 0, sizeof(nid));
    nid.cbSize = sizeof(nid);
    nid.hWnd = g_hidden_hwnd;
    nid.uID = 1u;
    Shell_NotifyIconW(NIM_DELETE, &nid);
    g_tray_installed = 0;
}

static int scream_ui_tray_install(void) {
    if (g_tray_installed) {
        return 1;
    }
    scream_ui_ensure_com();
    HWND hidden = scream_ui_ensure_hidden();
    if (hidden == NULL) {
        return 0;
    }
    NOTIFYICONDATAW nid;
    memset(&nid, 0, sizeof(nid));
    nid.cbSize = sizeof(nid);
    nid.hWnd = hidden;
    nid.uID = 1u;
    nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
    nid.uCallbackMessage = SCREAM_WM_TRAY;
    nid.hIcon = (HICON)LoadImageW(GetModuleHandleW(NULL), MAKEINTRESOURCEW(1), IMAGE_ICON, GetSystemMetrics(SM_CXSMICON), GetSystemMetrics(SM_CYSMICON), LR_DEFAULTCOLOR | LR_SHARED);
    if (nid.hIcon == NULL) {
        nid.hIcon = LoadIconW(GetModuleHandleW(NULL), MAKEINTRESOURCEW(1));
    }
    if (nid.hIcon == NULL) {
        nid.hIcon = LoadIconW(NULL, IDI_APPLICATION);
    }
    wcscpy(nid.szTip, scream_is_dev_profile() ? L"Screamshot Dev" : L"Screamshot");
    BOOL added = Shell_NotifyIconW(NIM_ADD, &nid);
    if (!added) {
        Shell_NotifyIconW(NIM_DELETE, &nid);
        added = Shell_NotifyIconW(NIM_ADD, &nid);
    }
    if (!added) {
        DWORD err = GetLastError();
        fprintf(stderr, "screamshot[win]: tray install ok=0 err=%lu\n", (unsigned long)err);
        if (g_tray_retries == 0) {
            SetTimer(hidden, SCREAM_TIMER_TRAY, 500u, NULL);
        }
        return 0;
    }
    g_tray_installed = 1;
    g_tray_retries = 0;
    KillTimer(hidden, SCREAM_TIMER_TRAY);
    fprintf(stderr, "screamshot[win]: tray install ok=1\n");
    if (!g_tray_atexit_registered) {
        atexit(scream_ui_tray_cleanup);
        g_tray_atexit_registered = 1;
    }
    return 1;
}

void scream_set_ui_host(uint64_t host) {
    g_ui_host = host;
    scream_win_enable_dpi_awareness();
    scream_ui_ensure_hidden();
    scream_ui_attach_subclass();
}

void scream_resize_window(uint32_t w, uint32_t h) {
    if (w > 0u) {
        g_min_w = w < 1060u ? w : 1060u;
    }
    if (h > 0u) {
        g_min_h = h < 600u ? h : 600u;
    }
    if (g_ui_host == 0u) {
        return;
    }
    blood_ui_set_logical_size(g_ui_host, w, h);
    double actual_w = (double)w;
    double actual_h = (double)h;
    HWND main = scream_win_main_hwnd();
    if (main != NULL) {
        RECT rc;
        if (GetClientRect(main, &rc) && rc.right > rc.left && rc.bottom > rc.top) {
            UINT dpi = GetDpiForWindow(main);
            if (dpi == 0u) {
                dpi = 96u;
            }
            double scale = (double)dpi / 96.0;
            actual_w = (double)(rc.right - rc.left) / scale;
            actual_h = (double)(rc.bottom - rc.top) / scale;
        }
    }
    (void)blood_ui_post_event(g_ui_host, 2u, 0u, (int64_t)llround(actual_w * 16.0), (int64_t)llround(actual_h * 16.0));
}

int32_t scream_is_dev_profile(void) {
    const char *profile = getenv("SCREAMSHOT_PROFILE");
    if (profile != NULL) {
        if (strcmp(profile, "dev") == 0) {
            return 1;
        }
        if (strcmp(profile, "prod") == 0 || strcmp(profile, "production") == 0) {
            return 0;
        }
    }
    wchar_t exe[4096];
    DWORD n = GetModuleFileNameW(NULL, exe, 4096);
    if (n == 0u || n >= 4096u) {
        return 1;
    }
    const wchar_t *base = exe;
    for (const wchar_t *p = exe; *p != L'\0'; p++) {
        if (*p == L'\\' || *p == L'/') {
            base = p + 1;
        }
    }
    if (scream_ui_wide_contains_ci(base, L"dev") || scream_ui_wide_contains_ci(base, L"-bin")) {
        return 1;
    }
    return 0;
}

int32_t scream_is_test_mode(void) {
    const char *value = getenv("SCREAMSHOT_TEST_MODE");
    return value != NULL && strcmp(value, "1") == 0 ? 1 : 0;
}

static void scream_ui_register_url_protocol(void) {
    if (scream_is_dev_profile()) {
        return;
    }
    wchar_t exe[4096];
    DWORD n = GetModuleFileNameW(NULL, exe, 4096);
    if (n == 0u || n >= 4096u) {
        return;
    }
    HKEY key = NULL;
    if (RegCreateKeyExW(HKEY_CURRENT_USER, L"Software\\Classes\\screamshot", 0u, NULL, 0u, KEY_SET_VALUE, NULL, &key, NULL) == ERROR_SUCCESS) {
        const wchar_t *desc = L"URL:Screamshot Protocol";
        RegSetValueExW(key, NULL, 0u, REG_SZ, (const BYTE *)desc, (DWORD)((wcslen(desc) + 1u) * sizeof(wchar_t)));
        const wchar_t *empty = L"";
        RegSetValueExW(key, L"URL Protocol", 0u, REG_SZ, (const BYTE *)empty, (DWORD)sizeof(wchar_t));
        RegCloseKey(key);
    }
    HKEY command_key = NULL;
    if (RegCreateKeyExW(HKEY_CURRENT_USER, L"Software\\Classes\\screamshot\\shell\\open\\command", 0u, NULL, 0u, KEY_SET_VALUE, NULL, &command_key, NULL) != ERROR_SUCCESS) {
        return;
    }
    wchar_t command[4200];
    size_t exe_len = (size_t)n;
    size_t pos = 0u;
    command[pos++] = L'"';
    memcpy(command + pos, exe, exe_len * sizeof(wchar_t));
    pos += exe_len;
    command[pos++] = L'"';
    command[pos++] = L' ';
    command[pos++] = L'"';
    command[pos++] = L'%';
    command[pos++] = L'1';
    command[pos++] = L'"';
    command[pos] = L'\0';
    RegSetValueExW(command_key, NULL, 0u, REG_SZ, (const BYTE *)command, (DWORD)((pos + 1u) * sizeof(wchar_t)));
    RegCloseKey(command_key);
}

int32_t scream_install_app(void) {
    scream_win_enable_dpi_awareness();
    scream_ui_ensure_com();
    int test_mode = scream_is_test_mode();
    if (!test_mode) {
        DWORD pids[2];
        if (GetConsoleProcessList(pids, 2) == 1) {
            FreeConsole();
        }
    }
    scream_ui_ensure_hidden();
    scream_ui_attach_subclass();
    HWND main = scream_win_main_hwnd();
    if (main != NULL) {
        scream_ui_ensure_appwindow(main);
    }
    if (!test_mode) {
        scream_ui_tray_install();
        scream_ui_register_url_protocol();
    }
    return 0;
}

void scream_activate_app(void) {
    if (scream_is_test_mode()) {
        return;
    }
    HWND main = scream_win_main_hwnd();
    if (main == NULL) {
        return;
    }
    if (IsIconic(main)) {
        ShowWindow(main, SW_RESTORE);
    } else {
        ShowWindow(main, SW_SHOW);
    }
    HWND foreground = GetForegroundWindow();
    DWORD foreground_tid = foreground != NULL ? GetWindowThreadProcessId(foreground, NULL) : 0u;
    DWORD current_tid = GetCurrentThreadId();
    int attached = 0;
    if (foreground_tid != 0u && foreground_tid != current_tid) {
        attached = AttachThreadInput(current_tid, foreground_tid, TRUE) ? 1 : 0;
    }
    AllowSetForegroundWindow(ASFW_ANY);
    SetForegroundWindow(main);
    BringWindowToTop(main);
    SetActiveWindow(main);
    if (attached) {
        AttachThreadInput(current_tid, foreground_tid, FALSE);
    }
}

int32_t scream_set_main_visible(int32_t visible) {
    scream_ui_attach_subclass();
    uint64_t ok = 1u;
    if (visible) {
        HWND main = scream_win_main_hwnd();
        if (main != NULL) {
            scream_ui_ensure_appwindow(main);
        }
    } else {
        scream_ui_cancel_taskbar_sync();
    }
    if (g_ui_host != 0u) {
        ok = blood_ui_set_visible(g_ui_host, visible ? 1u : 0u);
    }
    if (!visible) {
        HWND main = scream_win_main_hwnd();
        if (main != NULL) {
            ShowWindow(main, SW_HIDE);
        }
    }
    if (visible) {
        scream_activate_app();
        scream_ui_schedule_taskbar_sync();
    }
    return ok == 1u ? 0 : 1;
}

int32_t scream_post_action_delayed(int32_t action, int32_t delay_ms) {
    HWND hidden = scream_ui_ensure_hidden();
    if (hidden == NULL) {
        return 1;
    }
    if (delay_ms <= 0) {
        PostMessageW(hidden, SCREAM_WM_ACTION, (WPARAM)(intptr_t)action, 0u);
        return 0;
    }
    for (int i = 0; i < 32; i++) {
        if (!g_timers[i].used) {
            UINT_PTR id = g_next_timer_id++;
            if (g_next_timer_id == 0u) {
                g_next_timer_id = 100u;
            }
            if (SetTimer(hidden, id, (UINT)delay_ms, NULL) == 0u) {
                return 1;
            }
            g_timers[i].id = id;
            g_timers[i].action = action;
            g_timers[i].used = 1;
            return 0;
        }
    }
    PostMessageW(hidden, SCREAM_WM_ACTION, (WPARAM)(intptr_t)action, 0u);
    return 0;
}

int32_t scream_test_channel_send(const uint8_t *path, size_t path_len, const uint8_t *msg, size_t msg_len) {
    if (path == NULL || path_len == 0u || path_len >= 4000u || msg == NULL) {
        return 1;
    }
    wchar_t *wide_path = scream_win_utf8_to_wide(path, path_len, NULL);
    if (wide_path == NULL) {
        return 1;
    }
    HANDLE pipe = CreateFileW(wide_path, GENERIC_WRITE, 0u, NULL, OPEN_EXISTING, 0u, NULL);
    free(wide_path);
    if (pipe == INVALID_HANDLE_VALUE) {
        return 4;
    }
    size_t written = 0u;
    int ok = 1;
    while (written < msg_len) {
        size_t remaining = msg_len - written;
        DWORD chunk = (DWORD)(remaining > 0x40000000u ? 0x40000000u : remaining);
        DWORD wrote = 0u;
        if (!WriteFile(pipe, msg + written, chunk, &wrote, NULL) || wrote == 0u) {
            ok = 0;
            break;
        }
        written += (size_t)wrote;
    }
    CloseHandle(pipe);
    return ok ? 0 : 5;
}

static LRESULT CALLBACK scream_ui_hotkey_fallback_proc(int code, WPARAM wparam, LPARAM lparam) {
    if (code < 0 || g_recording || scream_win_picker_active) {
        return CallNextHookEx(NULL, code, wparam, lparam);
    }
    const KBDLLHOOKSTRUCT *info = (const KBDLLHOOKSTRUCT *)lparam;
    uint32_t vk = (uint32_t)info->vkCode;
    if (wparam == WM_KEYUP || wparam == WM_SYSKEYUP) {
        int is_mod = (vk == VK_CONTROL || vk == VK_LCONTROL || vk == VK_RCONTROL ||
            vk == VK_SHIFT || vk == VK_LSHIFT || vk == VK_RSHIFT ||
            vk == VK_MENU || vk == VK_LMENU || vk == VK_RMENU ||
            vk == VK_LWIN || vk == VK_RWIN);
        for (int slot = 1; slot <= 4; slot++) {
            if (is_mod || g_hotkey_vk[slot] == vk) {
                g_fallback_down[slot] = 0;
            }
        }
        return CallNextHookEx(NULL, code, wparam, lparam);
    }
    if (wparam == WM_KEYDOWN || wparam == WM_SYSKEYDOWN) {
        uint32_t cur_mods = 0u;
        if ((GetAsyncKeyState(VK_CONTROL) & 0x8000) != 0) {
            cur_mods |= MOD_CONTROL;
        }
        if ((GetAsyncKeyState(VK_SHIFT) & 0x8000) != 0) {
            cur_mods |= MOD_SHIFT;
        }
        if ((GetAsyncKeyState(VK_MENU) & 0x8000) != 0) {
            cur_mods |= MOD_ALT;
        }
        if ((GetAsyncKeyState(VK_LWIN) & 0x8000) != 0 || (GetAsyncKeyState(VK_RWIN) & 0x8000) != 0) {
            cur_mods |= MOD_WIN;
        }
        for (int slot = 1; slot <= 4; slot++) {
            if (!g_hotkey_registered[slot] && g_hotkey_vk[slot] == vk && g_hotkey_mods[slot] == cur_mods) {
                if (!g_fallback_down[slot]) {
                    g_fallback_down[slot] = 1;
                    if (g_hidden_hwnd != NULL) {
                        PostMessageW(g_hidden_hwnd, SCREAM_WM_ACTION, (WPARAM)(intptr_t)slot, 0u);
                    } else {
                        scream_ui_post_action(slot);
                    }
                }
                return 1;
            }
        }
    }
    return CallNextHookEx(NULL, code, wparam, lparam);
}

static void scream_ui_sync_fallback_hook(void) {
    int need = 0;
    for (int slot = 1; slot <= 4; slot++) {
        if (g_hotkey_vk[slot] != 0u && !g_hotkey_registered[slot]) {
            need = 1;
            break;
        }
    }
    if (need) {
        if (g_hotkey_fallback_hook == NULL) {
            memset(g_fallback_down, 0, sizeof(g_fallback_down));
            g_hotkey_fallback_hook = SetWindowsHookExW(WH_KEYBOARD_LL, scream_ui_hotkey_fallback_proc, GetModuleHandleW(NULL), 0u);
        }
    } else if (g_hotkey_fallback_hook != NULL) {
        UnhookWindowsHookEx(g_hotkey_fallback_hook);
        g_hotkey_fallback_hook = NULL;
        memset(g_fallback_down, 0, sizeof(g_fallback_down));
    }
}

int32_t scream_register_hotkey(int32_t slot, uint32_t key_code, uint32_t mods) {
    if (slot < 1 || slot > 4) {
        return 1;
    }
    HWND hidden = scream_ui_ensure_hidden();
    if (hidden == NULL) {
        return 1;
    }
    g_hotkey_vk[slot] = 0u;
    g_hotkey_mods[slot] = 0u;
    g_hotkey_registered[slot] = 0;
    g_fallback_down[slot] = 0;
    if (key_code == 0u) {
        scream_ui_clear_hotkey_label((int)slot);
        scream_ui_sync_fallback_hook();
        return 1;
    }
    UINT mod_bits = (UINT)(mods & (MOD_ALT | MOD_CONTROL | MOD_SHIFT));
    UINT hotkey_mods = SCREAM_MOD_NOREPEAT | mod_bits;
    g_hotkey_vk[slot] = key_code;
    g_hotkey_mods[slot] = (uint32_t)mod_bits;
    UnregisterHotKey(hidden, (int)slot);
    if (!RegisterHotKey(hidden, (int)slot, hotkey_mods, (UINT)key_code)) {
        DWORD err = GetLastError();
        scream_ui_sync_fallback_hook();
        int fallback_ok = g_hotkey_fallback_hook != NULL ? 1 : 0;
        fprintf(stderr, "screamshot[win]: RegisterHotKey failed slot=%d vk=0x%x mods=0x%x err=%lu fallback=%d\n", (int)slot, (unsigned)key_code, (unsigned)hotkey_mods, (unsigned long)err, fallback_ok);
        if (fallback_ok) {
            scream_ui_build_hotkey_label((int)slot, key_code, mods);
            return 0;
        }
        scream_ui_clear_hotkey_label((int)slot);
        return 1;
    }
    g_hotkey_registered[slot] = 1;
    scream_ui_sync_fallback_hook();
    scream_ui_build_hotkey_label((int)slot, key_code, mods);
    return 0;
}

int32_t scream_unregister_hotkey(int32_t slot) {
    if (slot < 1 || slot > 4) {
        return 1;
    }
    if (g_hidden_hwnd != NULL) {
        UnregisterHotKey(g_hidden_hwnd, (int)slot);
    }
    g_hotkey_vk[slot] = 0u;
    g_hotkey_mods[slot] = 0u;
    g_hotkey_registered[slot] = 0;
    g_fallback_down[slot] = 0;
    scream_ui_clear_hotkey_label((int)slot);
    scream_ui_sync_fallback_hook();
    return 0;
}

static int scream_ui_is_modifier_vk(DWORD vk) {
    return vk == VK_SHIFT || vk == VK_LSHIFT || vk == VK_RSHIFT ||
           vk == VK_CONTROL || vk == VK_LCONTROL || vk == VK_RCONTROL ||
           vk == VK_MENU || vk == VK_LMENU || vk == VK_RMENU ||
           vk == VK_LWIN || vk == VK_RWIN;
}

static uint32_t scream_ui_modifier_bits(DWORD vk) {
    if (vk == VK_SHIFT || vk == VK_LSHIFT || vk == VK_RSHIFT) {
        return MOD_SHIFT;
    }
    if (vk == VK_CONTROL || vk == VK_LCONTROL || vk == VK_RCONTROL) {
        return MOD_CONTROL;
    }
    if (vk == VK_MENU || vk == VK_LMENU || vk == VK_RMENU) {
        return MOD_ALT;
    }
    return 0u;
}

static int scream_ui_our_window_active(void) {
    HWND fg = GetForegroundWindow();
    if (fg == NULL) {
        return 0;
    }
    DWORD pid = 0u;
    GetWindowThreadProcessId(fg, &pid);
    return pid == GetCurrentProcessId() ? 1 : 0;
}

static LRESULT CALLBACK scream_ui_keyboard_hook_proc(int code, WPARAM wparam, LPARAM lparam) {
    if (code < 0 || !g_recording) {
        return CallNextHookEx(NULL, code, wparam, lparam);
    }
    const KBDLLHOOKSTRUCT *info = (const KBDLLHOOKSTRUCT *)lparam;
    DWORD vk = info->vkCode;
    if (wparam == WM_KEYDOWN || wparam == WM_SYSKEYDOWN) {
        uint32_t bits = scream_ui_modifier_bits(vk);
        if (bits != 0u) {
            g_rec_mods |= bits;
            g_record_mods = ((uint64_t)1u << 32) | ((uint64_t)g_rec_mods << 8);
            if (g_hidden_hwnd != NULL) {
                PostMessageW(g_hidden_hwnd, SCREAM_WM_ACTION, SCREAM_ACTION_HOTKEY_RECORDED, 0u);
            } else {
                scream_ui_post_action(SCREAM_ACTION_HOTKEY_RECORDED);
            }
            return CallNextHookEx(NULL, code, wparam, lparam);
        }
        if (scream_ui_is_modifier_vk(vk)) {
            return CallNextHookEx(NULL, code, wparam, lparam);
        }
        g_record_key = ((uint64_t)2u << 32) | ((uint64_t)g_rec_mods << 8) | (uint64_t)(vk & 0xffu);
        if (g_hidden_hwnd != NULL) {
            PostMessageW(g_hidden_hwnd, SCREAM_WM_ACTION, SCREAM_ACTION_HOTKEY_RECORDED, 0u);
        } else {
            scream_ui_post_action(SCREAM_ACTION_HOTKEY_RECORDED);
        }
        if (scream_ui_our_window_active()) {
            return 1;
        }
        return CallNextHookEx(NULL, code, wparam, lparam);
    }
    if (wparam == WM_KEYUP || wparam == WM_SYSKEYUP) {
        uint32_t bits = scream_ui_modifier_bits(vk);
        if (bits != 0u) {
            g_rec_mods &= ~bits;
            g_record_mods = ((uint64_t)1u << 32) | ((uint64_t)g_rec_mods << 8);
            if (g_hidden_hwnd != NULL) {
                PostMessageW(g_hidden_hwnd, SCREAM_WM_ACTION, SCREAM_ACTION_HOTKEY_RECORDED, 0u);
            } else {
                scream_ui_post_action(SCREAM_ACTION_HOTKEY_RECORDED);
            }
        }
    }
    return CallNextHookEx(NULL, code, wparam, lparam);
}

int32_t scream_hotkey_record(int32_t enabled) {
    g_record_key = 0u;
    g_record_mods = 0u;
    g_rec_mods = 0u;
    if (!enabled) {
        if (g_keyboard_hook != NULL) {
            UnhookWindowsHookEx(g_keyboard_hook);
            g_keyboard_hook = NULL;
        }
        g_recording = 0;
        return 0;
    }
    scream_ui_ensure_hidden();
    if (g_recording) {
        return 0;
    }
    g_keyboard_hook = SetWindowsHookExW(WH_KEYBOARD_LL, scream_ui_keyboard_hook_proc, GetModuleHandleW(NULL), 0u);
    if (g_keyboard_hook == NULL) {
        return 1;
    }
    g_recording = 1;
    return 0;
}

uint64_t scream_take_recorded_hotkey(void) {
    uint64_t value = g_record_key != 0u ? g_record_key : g_record_mods;
    if (g_record_key != 0u) {
        g_record_key = 0u;
    } else {
        g_record_mods = 0u;
    }
    return value;
}

int64_t scream_take_url(uint8_t *out, size_t out_len) {
    if (g_pending_url == NULL) {
        return 0;
    }
    size_t need = strlen(g_pending_url);
    if (need == 0u) {
        free(g_pending_url);
        g_pending_url = NULL;
        return 0;
    }
    if (out == NULL || out_len < need) {
        return (int64_t)need;
    }
    memcpy(out, g_pending_url, need);
    free(g_pending_url);
    g_pending_url = NULL;
    return (int64_t)need;
}

int32_t scream_win_prepare_gui_process(void) {
    scream_win_enable_dpi_awareness();
    if (!scream_is_test_mode()) {
        DWORD pids[2];
        if (GetConsoleProcessList(pids, 2) == 1) {
            FreeConsole();
        }
    }
    return 0;
}

static HANDLE g_instance_mutex = NULL;

int32_t scream_win_check_existing_instance(int32_t silent) {
    const wchar_t *mutex_name = scream_is_dev_profile() ? L"Local\\ScreamshotInstanceDev" : L"Local\\ScreamshotInstance";
    DWORD err = 0u;
    if (g_instance_mutex == NULL) {
        g_instance_mutex = CreateMutexW(NULL, FALSE, mutex_name);
        err = GetLastError();
    }
    const wchar_t *title = scream_is_dev_profile() ? SCREAM_MSG_TARGET_DEV : SCREAM_MSG_TARGET;
    HWND existing = FindWindowW(SCREAM_HIDDEN_CLASS, title);
    if (existing != NULL || err == ERROR_ALREADY_EXISTS) {
        if (!silent && existing != NULL) {
            PostMessageW(existing, SCREAM_WM_ACTION, (WPARAM)(intptr_t)SCREAM_ACTION_REOPEN, 0u);
        }
        return 1;
    }
    return 0;
}

int32_t scream_win_handle_url_arg(const uint8_t *url, size_t url_len) {
    if (url == NULL || url_len == 0u || url_len > (size_t)UINT32_MAX) {
        return 0;
    }
    const wchar_t *title = scream_is_dev_profile() ? SCREAM_MSG_TARGET_DEV : SCREAM_MSG_TARGET;
    HWND existing = FindWindowW(SCREAM_HIDDEN_CLASS, title);
    if (existing != NULL) {
        COPYDATASTRUCT cds;
        cds.dwData = SCREAM_COPYDATA_URL;
        cds.cbData = (DWORD)url_len;
        cds.lpData = (void *)url;
        DWORD_PTR result = 0u;
        LRESULT sent = SendMessageTimeoutW(existing, WM_COPYDATA, (WPARAM)0, (LPARAM)&cds, SMTO_ABORTIFHUNG, 2000u, &result);
        if (sent != 0) {
            return 1;
        }
    }
    char *copy = (char *)malloc(url_len + 1u);
    if (copy == NULL) {
        return 0;
    }
    memcpy(copy, url, url_len);
    copy[url_len] = '\0';
    free(g_pending_url);
    g_pending_url = copy;
    return 0;
}

static int64_t scream_ui_resource_icon_png(uint8_t *out, size_t out_len) {
    HMODULE module = GetModuleHandleW(NULL);
    if (module == NULL) {
        return -1;
    }
    HRSRC group = FindResourceW(module, MAKEINTRESOURCEW(1), RT_GROUP_ICON);
    if (group == NULL) {
        return -1;
    }
    HGLOBAL group_handle = LoadResource(module, group);
    if (group_handle == NULL) {
        return -1;
    }
    const BYTE *group_data = (const BYTE *)LockResource(group_handle);
    if (group_data == NULL) {
        return -1;
    }
    int icon_id = LookupIconIdFromDirectoryEx((PBYTE)group_data, TRUE, 256, 256, LR_DEFAULTCOLOR);
    if (icon_id == 0) {
        return -1;
    }
    HRSRC icon = FindResourceW(module, MAKEINTRESOURCEW((WORD)icon_id), RT_ICON);
    if (icon == NULL) {
        return -1;
    }
    DWORD size = SizeofResource(module, icon);
    if (size < 8u) {
        return -1;
    }
    HGLOBAL icon_handle = LoadResource(module, icon);
    if (icon_handle == NULL) {
        return -1;
    }
    const BYTE *data = (const BYTE *)LockResource(icon_handle);
    if (data == NULL) {
        return -1;
    }
    static const BYTE png_signature[8] = {0x89u, 0x50u, 0x4Eu, 0x47u, 0x0Du, 0x0Au, 0x1Au, 0x0Au};
    if (memcmp(data, png_signature, 8u) != 0) {
        return -1;
    }
    if (out == NULL || out_len < (size_t)size) {
        return (int64_t)size;
    }
    memcpy(out, data, (size_t)size);
    return (int64_t)size;
}

int64_t scream_app_icon_png(uint8_t *out, size_t out_len) {
    int64_t resource = scream_ui_resource_icon_png(out, out_len);
    if (resource > 0) {
        return resource;
    }
    wchar_t exe[4096];
    DWORD n = GetModuleFileNameW(NULL, exe, 4096);
    if (n == 0u || n >= 4096u) {
        return -1;
    }
    size_t dir_len = 0u;
    for (size_t i = 0u; i < (size_t)n; i++) {
        if (exe[i] == L'\\' || exe[i] == L'/') {
            dir_len = i;
        }
    }
    if (dir_len > 3900u) {
        return -1;
    }
    wchar_t dir[4096];
    memcpy(dir, exe, dir_len * sizeof(wchar_t));
    dir[dir_len] = L'\0';
    const wchar_t *names[2];
    if (scream_is_dev_profile()) {
        names[0] = L"icon-1024-dev.png";
        names[1] = L"icon-1024.png";
    } else {
        names[0] = L"icon-1024.png";
        names[1] = L"icon-1024-dev.png";
    }
    const wchar_t *subdirs[4];
    subdirs[0] = L"";
    subdirs[1] = L"Resources\\";
    subdirs[2] = L"assets\\";
    subdirs[3] = L"..\\assets\\";
    for (int s = 0; s < 4; s++) {
        for (int k = 0; k < 2; k++) {
            size_t sub_len = wcslen(subdirs[s]);
            size_t name_len = wcslen(names[k]);
            if (dir_len + 1u + sub_len + name_len + 1u > 4096u) {
                continue;
            }
            wchar_t path[4096];
            size_t offset = 0u;
            memcpy(path + offset, dir, dir_len * sizeof(wchar_t));
            offset += dir_len;
            path[offset++] = L'\\';
            memcpy(path + offset, subdirs[s], sub_len * sizeof(wchar_t));
            offset += sub_len;
            memcpy(path + offset, names[k], name_len * sizeof(wchar_t));
            offset += name_len;
            path[offset] = L'\0';
            size_t len = 0u;
            uint8_t *bytes = scream_win_read_file_all(path, &len);
            if (bytes == NULL || len == 0u) {
                free(bytes);
                continue;
            }
            if (out == NULL || out_len < len) {
                free(bytes);
                return (int64_t)len;
            }
            memcpy(out, bytes, len);
            free(bytes);
            return (int64_t)len;
        }
    }
    return -1;
}

static void scream_ui_pin_cleanup(ScreamPin *pin) {
    ScreamPin **current = &g_pins;
    while (*current != NULL) {
        if (*current == pin) {
            *current = pin->next;
            break;
        }
        current = &(*current)->next;
    }
    size_t remaining = 0u;
    for (ScreamPin *p = g_pins; p != NULL; p = p->next) {
        remaining++;
    }
    int64_t id = pin->id;
    free(pin->bgra);
    free(pin);
    fprintf(stderr, "screamshot[pin]: close id=%ld remaining=%lu\n", (long)id, (unsigned long)remaining);
}

static void scream_ui_close_all_pins(void) {
    for (int guard = 0; guard < 1024 && g_pins != NULL; guard++) {
        HWND hwnd = g_pins->hwnd;
        if (hwnd == NULL) {
            ScreamPin *pin = g_pins;
            scream_ui_pin_cleanup(pin);
            continue;
        }
        DestroyWindow(hwnd);
    }
}

static void scream_ui_pin_close_button_rect(int cw, int ch, RECT *out) {
    (void)ch;
    int size = 24;
    out->right = cw - 8;
    out->top = 8;
    out->left = out->right - size;
    out->bottom = out->top + size;
}

static void scream_ui_pin_premul_sample(const uint8_t *src, double out[4]) {
    double alpha = (double)src[3];
    out[0] = (double)src[0] * alpha / 255.0;
    out[1] = (double)src[1] * alpha / 255.0;
    out[2] = (double)src[2] * alpha / 255.0;
    out[3] = alpha;
}

static void scream_ui_pin_scale(const uint8_t *src, int sw, int sh, uint8_t *dst, int dw, int dh) {
    for (int y = 0; y < dh; y++) {
        double sy = ((double)y + 0.5) * (double)sh / (double)dh - 0.5;
        int y0 = (int)floor(sy);
        double fy = sy - (double)y0;
        if (y0 < 0) {
            y0 = 0;
            fy = 0.0;
        }
        int y1 = y0 + 1;
        if (y1 >= sh) {
            y1 = sh - 1;
            fy = 0.0;
        }
        for (int x = 0; x < dw; x++) {
            double sx = ((double)x + 0.5) * (double)sw / (double)dw - 0.5;
            int x0 = (int)floor(sx);
            double fx = sx - (double)x0;
            if (x0 < 0) {
                x0 = 0;
                fx = 0.0;
            }
            int x1 = x0 + 1;
            if (x1 >= sw) {
                x1 = sw - 1;
                fx = 0.0;
            }
            const uint8_t *p00 = src + ((size_t)y0 * (size_t)sw + (size_t)x0) * 4u;
            const uint8_t *p10 = src + ((size_t)y0 * (size_t)sw + (size_t)x1) * 4u;
            const uint8_t *p01 = src + ((size_t)y1 * (size_t)sw + (size_t)x0) * 4u;
            const uint8_t *p11 = src + ((size_t)y1 * (size_t)sw + (size_t)x1) * 4u;
            double s00[4];
            double s10[4];
            double s01[4];
            double s11[4];
            scream_ui_pin_premul_sample(p00, s00);
            scream_ui_pin_premul_sample(p10, s10);
            scream_ui_pin_premul_sample(p01, s01);
            scream_ui_pin_premul_sample(p11, s11);
            double w00 = (1.0 - fx) * (1.0 - fy);
            double w10 = fx * (1.0 - fy);
            double w01 = (1.0 - fx) * fy;
            double w11 = fx * fy;
            uint8_t *d = dst + ((size_t)y * (size_t)dw + (size_t)x) * 4u;
            for (int c = 0; c < 4; c++) {
                double v = s00[c] * w00 + s10[c] * w10 + s01[c] * w01 + s11[c] * w11;
                if (v < 0.0) {
                    v = 0.0;
                }
                if (v > 255.0) {
                    v = 255.0;
                }
                d[c] = (uint8_t)(v + 0.5);
            }
        }
    }
}

static void scream_ui_pin_draw_close(uint8_t *pixels, int w, int h) {
    if (pixels == NULL || w <= 0 || h <= 0) {
        return;
    }
    RECT rect;
    scream_ui_pin_close_button_rect(w, h, &rect);
    int cx = (rect.left + rect.right) / 2;
    int cy = (rect.top + rect.bottom) / 2;
    int radius = (rect.right - rect.left) / 2;
    for (int y = rect.top; y < rect.bottom; y++) {
        if (y < 0 || y >= h) {
            continue;
        }
        for (int x = rect.left; x < rect.right; x++) {
            if (x < 0 || x >= w) {
                continue;
            }
            int dx = x - cx;
            int dy = y - cy;
            if (dx * dx + dy * dy > radius * radius) {
                continue;
            }
            uint8_t *p = pixels + ((size_t)y * (size_t)w + (size_t)x) * 4u;
            p[0] = 0u;
            p[1] = 0u;
            p[2] = 0u;
            p[3] = 158u;
            int adx = dx < 0 ? -dx : dx;
            int ady = dy < 0 ? -dy : dy;
            if (adx <= 5 && ady <= 5 && (adx - ady) <= 1 && (ady - adx) <= 1) {
                p[0] = 255u;
                p[1] = 255u;
                p[2] = 255u;
                p[3] = 255u;
            }
        }
    }
}

static void scream_ui_pin_update_layered(HWND hwnd, ScreamPin *pin) {
    if (hwnd == NULL || pin == NULL || pin->bgra == NULL || pin->width <= 0 || pin->height <= 0) {
        return;
    }
    double scale = pin->base_scale * pin->zoom;
    int dw = (int)llround((double)pin->width * scale);
    int dh = (int)llround((double)pin->height * scale);
    if (dw < 1) {
        dw = 1;
    }
    if (dh < 1) {
        dh = 1;
    }
    if (dw > 8192) {
        dw = 8192;
    }
    if (dh > 8192) {
        dh = 8192;
    }
    size_t total = (size_t)dw * (size_t)dh * 4u;
    if (total == 0u || total > (size_t)UINT_MAX) {
        return;
    }
    uint8_t *pixels = (uint8_t *)calloc(1u, total);
    if (pixels == NULL) {
        return;
    }
    scream_ui_pin_scale(pin->bgra, pin->width, pin->height, pixels, dw, dh);
    if (pin->show_close) {
        scream_ui_pin_draw_close(pixels, dw, dh);
    }
    BITMAPINFO bmi;
    memset(&bmi, 0, sizeof(bmi));
    bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    bmi.bmiHeader.biWidth = dw;
    bmi.bmiHeader.biHeight = -dh;
    bmi.bmiHeader.biPlanes = 1;
    bmi.bmiHeader.biBitCount = 32;
    bmi.bmiHeader.biCompression = BI_RGB;
    HDC screen = GetDC(NULL);
    HDC mem = screen != NULL ? CreateCompatibleDC(screen) : NULL;
    void *bits = NULL;
    HBITMAP bmp = mem != NULL ? CreateDIBSection(mem, &bmi, DIB_RGB_COLORS, &bits, NULL, 0) : NULL;
    if (bmp != NULL && bits != NULL) {
        memcpy(bits, pixels, total);
        HGDIOBJ old = SelectObject(mem, bmp);
        RECT rect;
        GetWindowRect(hwnd, &rect);
        POINT dst;
        dst.x = rect.left;
        dst.y = rect.top;
        SIZE size;
        size.cx = dw;
        size.cy = dh;
        POINT src;
        src.x = 0;
        src.y = 0;
        BLENDFUNCTION blend;
        blend.BlendOp = AC_SRC_OVER;
        blend.BlendFlags = 0;
        blend.SourceConstantAlpha = 255;
        blend.AlphaFormat = AC_SRC_ALPHA;
        UpdateLayeredWindow(hwnd, screen, &dst, &size, mem, &src, 0u, &blend, ULW_ALPHA);
        SelectObject(mem, old);
    }
    if (bmp != NULL) {
        DeleteObject(bmp);
    }
    if (mem != NULL) {
        DeleteDC(mem);
    }
    if (screen != NULL) {
        ReleaseDC(NULL, screen);
    }
    free(pixels);
    pin->display_w = dw;
    pin->display_h = dh;
}

static void scream_ui_pin_copy_image(ScreamPin *pin) {
    if (pin == NULL || pin->bgra == NULL || pin->width <= 0 || pin->height <= 0) {
        return;
    }
    uint8_t *png = NULL;
    size_t png_len = 0u;
    if (scream_win_wic_encode_png(pin->bgra, (uint32_t)pin->width, (uint32_t)pin->height, &png, &png_len) != 0 || png == NULL) {
        free(png);
        return;
    }
    (void)scream_win_set_clipboard_image(png, png_len);
    free(png);
}

static LRESULT CALLBACK scream_ui_pin_proc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
    if (message == WM_NCCREATE) {
        CREATESTRUCTW *create = (CREATESTRUCTW *)lparam;
        SetWindowLongPtrW(hwnd, GWLP_USERDATA, (LONG_PTR)create->lpCreateParams);
        return TRUE;
    }
    ScreamPin *pin = (ScreamPin *)GetWindowLongPtrW(hwnd, GWLP_USERDATA);
    switch (message) {
        case WM_LBUTTONDOWN: {
            if (pin == NULL) {
                break;
            }
            SetForegroundWindow(hwnd);
            SetFocus(hwnd);
            int x = (int)(short)LOWORD(lparam);
            int y = (int)(short)HIWORD(lparam);
            RECT close_rect;
            scream_ui_pin_close_button_rect(pin->display_w, pin->display_h, &close_rect);
            if (pin->show_close && x >= close_rect.left && x <= close_rect.right && y >= close_rect.top && y <= close_rect.bottom) {
                DestroyWindow(hwnd);
                return 0;
            }
            POINT cursor;
            GetCursorPos(&cursor);
            RECT window_rect;
            GetWindowRect(hwnd, &window_rect);
            pin->drag_offset.x = cursor.x - window_rect.left;
            pin->drag_offset.y = cursor.y - window_rect.top;
            pin->dragging = 1;
            SetCapture(hwnd);
            return 0;
        }
        case WM_LBUTTONDBLCLK: {
            DestroyWindow(hwnd);
            return 0;
        }
        case WM_MOUSEMOVE: {
            if (pin == NULL || !pin->dragging) {
                break;
            }
            POINT cursor;
            GetCursorPos(&cursor);
            SetWindowPos(hwnd, NULL, cursor.x - pin->drag_offset.x, cursor.y - pin->drag_offset.y, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
            return 0;
        }
        case WM_LBUTTONUP: {
            if (pin != NULL && pin->dragging) {
                pin->dragging = 0;
                ReleaseCapture();
            }
            return 0;
        }
        case WM_MOUSEWHEEL: {
            if (pin == NULL) {
                break;
            }
            short delta = (short)HIWORD(wparam);
            double factor = 1.0 + ((double)delta / 120.0) * 0.1;
            if (factor < 0.5) {
                factor = 0.5;
            }
            if (factor > 1.5) {
                factor = 1.5;
            }
            double zoom = pin->zoom * factor;
            if (zoom < 0.25) {
                zoom = 0.25;
            }
            if (zoom > 4.0) {
                zoom = 4.0;
            }
            pin->zoom = zoom;
            scream_ui_pin_update_layered(hwnd, pin);
            return 0;
        }
        case WM_KEYDOWN: {
            if (wparam == VK_ESCAPE) {
                DestroyWindow(hwnd);
                return 0;
            }
            break;
        }
        case WM_RBUTTONUP: {
            HMENU menu = CreatePopupMenu();
            if (menu == NULL) {
                return 0;
            }
            AppendMenuW(menu, MF_STRING, 1u, L"画像をコピー");
            AppendMenuW(menu, MF_STRING, 2u, L"ピンを閉じる");
            AppendMenuW(menu, MF_STRING, 3u, L"すべてのピンを閉じる");
            POINT point;
            point.x = 0;
            point.y = 0;
            GetCursorPos(&point);
            SetForegroundWindow(hwnd);
            UINT command = (UINT)TrackPopupMenu(menu, TPM_RIGHTBUTTON | TPM_RETURNCMD | TPM_NONOTIFY, point.x, point.y, 0, hwnd, NULL);
            DestroyMenu(menu);
            PostMessageW(hwnd, WM_NULL, 0u, 0u);
            if (command == 1u) {
                scream_ui_pin_copy_image(pin);
            } else if (command == 2u) {
                DestroyWindow(hwnd);
            } else if (command == 3u) {
                scream_ui_close_all_pins();
            }
            return 0;
        }
        case WM_CLOSE:
            DestroyWindow(hwnd);
            return 0;
        case WM_DESTROY: {
            ScreamPin *owned = (ScreamPin *)GetWindowLongPtrW(hwnd, GWLP_USERDATA);
            if (owned != NULL) {
                SetWindowLongPtrW(hwnd, GWLP_USERDATA, 0);
                scream_ui_pin_cleanup(owned);
            }
            return 0;
        }
        default:
            break;
    }
    return DefWindowProcW(hwnd, message, wparam, lparam);
}

static int scream_ui_register_pin_class(void) {
    if (g_pin_class_registered) {
        return 1;
    }
    WNDCLASSEXW wc;
    memset(&wc, 0, sizeof(wc));
    wc.cbSize = sizeof(wc);
    wc.style = CS_DBLCLKS;
    wc.lpfnWndProc = scream_ui_pin_proc;
    wc.hInstance = GetModuleHandleW(NULL);
    wc.hCursor = LoadCursorW(NULL, IDC_ARROW);
    wc.lpszClassName = L"ScreamshotWinPin";
    if (!RegisterClassExW(&wc) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) {
        return 0;
    }
    g_pin_class_registered = 1;
    return 1;
}

static int64_t scream_ui_create_pin(uint8_t *bgra_owned, int width, int height) {
    if (bgra_owned == NULL || width <= 0 || height <= 0) {
        free(bgra_owned);
        return -1;
    }
    if (!scream_ui_register_pin_class()) {
        free(bgra_owned);
        return -1;
    }
    double base_scale = 1.0;
    double max_side = 520.0;
    if ((double)width > max_side || (double)height > max_side) {
        double longer = (double)(width > height ? width : height);
        base_scale = max_side / longer;
    }
    int display_w = (int)llround((double)width * base_scale);
    int display_h = (int)llround((double)height * base_scale);
    if (display_w < 1) {
        display_w = 1;
    }
    if (display_h < 1) {
        display_h = 1;
    }
    size_t index = 0u;
    for (ScreamPin *p = g_pins; p != NULL; p = p->next) {
        index++;
    }
    int screen_w = GetSystemMetrics(SM_CXSCREEN);
    int screen_h = GetSystemMetrics(SM_CYSCREEN);
    int x = 80 + 26 * (int)index;
    int y = 80 + 26 * (int)index;
    if (screen_w > 0 && x + display_w > screen_w) {
        x = screen_w - display_w - 20;
    }
    if (screen_h > 0 && y + display_h > screen_h) {
        y = screen_h - display_h - 20;
    }
    if (x < 0) {
        x = 0;
    }
    if (y < 0) {
        y = 0;
    }
    ScreamPin *pin = (ScreamPin *)calloc(1, sizeof(ScreamPin));
    if (pin == NULL) {
        free(bgra_owned);
        return -1;
    }
    pin->id = ++g_pin_seq;
    pin->bgra = bgra_owned;
    pin->width = width;
    pin->height = height;
    pin->base_scale = base_scale;
    pin->zoom = 1.0;
    pin->display_w = display_w;
    pin->display_h = display_h;
    pin->show_close = 1;
    HWND hwnd = CreateWindowExW(WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TOOLWINDOW, L"ScreamshotWinPin", L"", WS_POPUP, x, y, display_w, display_h, NULL, NULL, GetModuleHandleW(NULL), (LPVOID)pin);
    if (hwnd == NULL) {
        free(bgra_owned);
        free(pin);
        return -1;
    }
    pin->hwnd = hwnd;
    pin->next = g_pins;
    g_pins = pin;
    scream_ui_pin_update_layered(hwnd, pin);
    ShowWindow(hwnd, SW_SHOWNOACTIVATE);
    SetWindowPos(hwnd, HWND_TOPMOST, x, y, 0, 0, SWP_NOSIZE | SWP_NOACTIVATE);
    return pin->id;
}

int64_t scream_pin_png(const uint8_t *png, size_t png_len) {
    if (png == NULL || png_len == 0u) {
        return -1;
    }
    uint8_t *bgra = NULL;
    uint32_t w = 0u;
    uint32_t h = 0u;
    if (scream_win_wic_decode(png, png_len, 1, &bgra, &w, &h) != 0 || bgra == NULL) {
        return -1;
    }
    return scream_ui_create_pin(bgra, (int)w, (int)h);
}

int64_t scream_pin_rgba(const uint8_t *pixels, size_t pixels_len, uint32_t w, uint32_t h) {
    if (pixels == NULL || w == 0u || h == 0u) {
        return -1;
    }
    size_t sw = (size_t)w;
    size_t sh = (size_t)h;
    if (sh > SIZE_MAX / 4u / sw) {
        return -1;
    }
    size_t need = sw * sh * 4u;
    if (pixels_len < need) {
        return -1;
    }
    uint8_t *bgra = (uint8_t *)malloc(need);
    if (bgra == NULL) {
        return -1;
    }
    for (size_t i = 0u; i < sw * sh; i++) {
        bgra[i * 4u + 0u] = pixels[i * 4u + 2u];
        bgra[i * 4u + 1u] = pixels[i * 4u + 1u];
        bgra[i * 4u + 2u] = pixels[i * 4u + 0u];
        bgra[i * 4u + 3u] = pixels[i * 4u + 3u];
    }
    return scream_ui_create_pin(bgra, (int)w, (int)h);
}

int32_t scream_color_panel_open(uint32_t rgba) {
    CHOOSECOLORW cc;
    memset(&cc, 0, sizeof(cc));
    cc.lStructSize = sizeof(cc);
    cc.hwndOwner = scream_win_main_hwnd();
    cc.rgbResult = RGB((BYTE)((rgba >> 24) & 0xffu), (BYTE)((rgba >> 16) & 0xffu), (BYTE)((rgba >> 8) & 0xffu));
    cc.lpCustColors = g_custom_colors;
    cc.Flags = CC_FULLOPEN | CC_RGBINIT;
    g_picked_color = 0u;
    if (!ChooseColorW(&cc)) {
        return CommDlgExtendedError() == 0u ? 0 : 1;
    }
    uint32_t r = (uint32_t)GetRValue(cc.rgbResult);
    uint32_t g = (uint32_t)GetGValue(cc.rgbResult);
    uint32_t b = (uint32_t)GetBValue(cc.rgbResult);
    g_picked_color = (r << 24) | (g << 16) | (b << 8) | 0xFFu;
    scream_ui_post_action(SCREAM_ACTION_COLOR_PICKED);
    return 0;
}

uint64_t scream_take_picked_color(void) {
    uint64_t value = (uint64_t)g_picked_color;
    g_picked_color = 0u;
    return value;
}

int32_t scream_step_aside(void) {
    if (scream_is_test_mode()) {
        return 0;
    }
    int32_t state = 0;
    HWND main = scream_win_main_hwnd();
    if (main != NULL && IsWindowVisible(main)) {
        state |= 1;
        if (GetForegroundWindow() == main) {
            state |= 2;
        }
    }
    for (ScreamPin *p = g_pins; p != NULL; p = p->next) {
        if (p->hwnd != NULL && IsWindowVisible(p->hwnd)) {
            ShowWindow(p->hwnd, SW_HIDE);
            p->hidden_by_step = 1;
            state |= 4;
        }
    }
    if ((state & 1) != 0) {
        scream_ui_cancel_taskbar_sync();
        ShowWindow(main, SW_HIDE);
    }
    DwmFlush();
    return state;
}

static void scream_win_restore_stepped_pins(void) {
    for (ScreamPin *p = g_pins; p != NULL; p = p->next) {
        if (p->hidden_by_step && p->hwnd != NULL) {
            ShowWindow(p->hwnd, SW_SHOWNOACTIVATE);
            p->hidden_by_step = 0;
        }
    }
}

void scream_step_back(int32_t state) {
    if (state == 0) {
        return;
    }
    if ((state & 4) != 0) {
        scream_win_restore_stepped_pins();
    }
    if ((state & 1) == 0) {
        return;
    }
    HWND main = scream_win_main_hwnd();
    if (main == NULL) {
        return;
    }
    ShowWindow(main, SW_SHOWNOACTIVATE);
    if ((state & 2) != 0) {
        SetForegroundWindow(main);
    }
    scream_ui_schedule_taskbar_sync();
}

int32_t scream_update_menu_state(int32_t has_image, int32_t can_prev, int32_t can_next) {
    g_menu_has_image = has_image;
    g_menu_can_prev = can_prev;
    g_menu_can_next = can_next;
    return 0;
}

int32_t scream_request_screen_recording(void) {
    return 0;
}
