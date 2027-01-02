
#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Carbon/Carbon.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <ApplicationServices/ApplicationServices.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <errno.h>
#include <math.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <fcntl.h>
#include <dlfcn.h>
#include <stdio.h>
#include "shared/screamshot_actions.h"

@class ScreamAppDelegate;

extern uint64_t blood_ui_post_event(uint64_t host, uint64_t kind, uint64_t mods, int64_t a, int64_t b);
extern uint64_t blood_ui_set_visible(uint64_t host, uint64_t visible);
extern void blood_ui_set_logical_size(uint64_t host, uint32_t w_pt, uint32_t h_pt);
static CGDirectDisplayID scream_ui_cursor_display(void);
extern uint64_t scream_display_pixels(uint32_t display_id);

static void scream_set_min_size(uint32_t w_pt, uint32_t h_pt);

static uint64_t g_ui_host = 0u;
static NSStatusItem *g_status_item = nil;
static NSMenu *g_status_menu = nil;
static id g_menu_target = nil;
static id g_url_handler = nil;
static char *g_pending_url = NULL;
static EventHandlerRef g_hotkey_handler = NULL;
static EventHotKeyRef g_hotkey_refs[5] = { NULL, NULL, NULL, NULL, NULL };
static NSMutableArray *g_pins = nil;
static NSInteger g_pin_seq = 0;
static void scream_close_all_pins(void);
static int g_picker_active = 0;
static int32_t g_menu_has_image = 0;
static int32_t g_menu_can_prev = 0;
static int32_t g_menu_can_next = 0;
static int g_capture_menu_installed = 0;
static NSMenu *g_dock_menu = nil;
static id g_app_delegate = nil;
static id g_window_delegate = nil;
static BOOL g_quitting = NO;
static NSColorPanel *g_color_panel = nil;
static id g_color_panel_target = nil;
static uint32_t g_picked_color = 0u;

static void scream_install_window_delegate(void);

static int scream_profile_dev(void) {
    const char *p = getenv("SCREAMSHOT_PROFILE");
    if (p != NULL) {
        if (strcmp(p, "dev") == 0) return 1;
        if (strcmp(p, "prod") == 0 || strcmp(p, "production") == 0) return 0;
    }
    NSBundle *b = [NSBundle mainBundle];
    if (b == nil) return 1;
    NSString *bid = b.bundleIdentifier;
    if (bid == nil || bid.length == 0) return 1;
    NSString *path = b.bundlePath;
    if (path == nil) return 1;
    return [path hasPrefix:@"/Applications/"] ? 0 : 1;
}

static void scream_post_action(int32_t action);
@class ScreamPickerView;
static ScreamPickerView *g_test_picker_view = nil;
static void scream_test_pick_own(void);
static void scream_test_pick_rect(double x, double y, double w, double h);

static int g_test_channel_fd = -1;
static dispatch_source_t g_test_channel_source = nil;
static char g_test_channel_path[512];

static void scream_test_channel_line(const char *line) {
    if (g_ui_host == 0u) return;
    if (strncmp(line, "key ", 4) == 0) {
        long code = 0;
        long mods = 0;
        if (sscanf(line + 4, "%ld %ld", &code, &mods) == 2) {
            (void)blood_ui_post_event(g_ui_host, 7u, (uint64_t)mods, (int64_t)code, 0);
        }
    } else if (strncmp(line, "nskey ", 6) == 0) {
        long code = 0;
        long flags = 0;
        if (sscanf(line + 6, "%ld %ld", &code, &flags) == 2) {
            NSEvent *ev = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:(NSEventModifierFlags)flags timestamp:0 windowNumber:0 context:nil characters:@"" charactersIgnoringModifiers:@"" isARepeat:NO keyCode:(unsigned short)code];
            if (ev != nil) [NSApp postEvent:ev atStart:NO];
        }
    } else if (strncmp(line, "action ", 7) == 0) {
        long action = 0;
        if (sscanf(line + 7, "%ld", &action) == 1) {
            scream_post_action((int32_t)action);
        }
    } else if (strncmp(line, "move ", 5) == 0) {
        double x = 0.0;
        double y = 0.0;
        if (sscanf(line + 5, "%lf %lf", &x, &y) == 2) {
            (void)blood_ui_post_event(g_ui_host, 3u, 0u, (int64_t)llround(x * 16.0), (int64_t)llround(y * 16.0));
        }
    } else if (strncmp(line, "click ", 6) == 0) {
        double x = 0.0;
        double y = 0.0;
        if (sscanf(line + 6, "%lf %lf", &x, &y) == 2) {
            int64_t px = (int64_t)llround(x * 16.0);
            int64_t py = (int64_t)llround(y * 16.0);
            (void)blood_ui_post_event(g_ui_host, 3u, 0u, px, py);
            (void)blood_ui_post_event(g_ui_host, 4u, 0u, px, py);
            (void)blood_ui_post_event(g_ui_host, 5u, 0u, px, py);
        }
    } else if (strncmp(line, "drag ", 5) == 0) {
        double x1 = 0.0;
        double y1 = 0.0;
        double x2 = 0.0;
        double y2 = 0.0;
        if (sscanf(line + 5, "%lf %lf %lf %lf", &x1, &y1, &x2, &y2) == 4) {
            int64_t ax = (int64_t)llround(x1 * 16.0);
            int64_t ay = (int64_t)llround(y1 * 16.0);
            int64_t bx = (int64_t)llround(x2 * 16.0);
            int64_t by = (int64_t)llround(y2 * 16.0);
            (void)blood_ui_post_event(g_ui_host, 3u, 0u, ax, ay);
            (void)blood_ui_post_event(g_ui_host, 4u, 0u, ax, ay);
            (void)blood_ui_post_event(g_ui_host, 3u, 0u, bx, by);
            (void)blood_ui_post_event(g_ui_host, 5u, 0u, bx, by);
        }
    } else if (strncmp(line, "pickown", 7) == 0) {
        scream_test_pick_own();
    } else if (strncmp(line, "pickrect ", 9) == 0) {
        double x = 0.0;
        double y = 0.0;
        double w = 0.0;
        double h = 0.0;
        if (sscanf(line + 9, "%lf %lf %lf %lf", &x, &y, &w, &h) == 4) scream_test_pick_rect(x, y, w, h);
    } else if (strncmp(line, "pinclose", 8) == 0) {
        scream_close_all_pins();
    }
}

static void scream_test_channel_start(void) {
    if (g_test_channel_fd >= 0) return;
    const char *path = getenv("SCREAMSHOT_TEST_CHANNEL");
    if (path == NULL || path[0] == '\0') return;
    snprintf(g_test_channel_path, sizeof(g_test_channel_path), "%s", path);
    unlink(g_test_channel_path);
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return;
    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    if (strlen(g_test_channel_path) >= sizeof(addr.sun_path)) {
        close(fd);
        return;
    }
    strncpy(addr.sun_path, g_test_channel_path, sizeof(addr.sun_path) - 1);
    if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        close(fd);
        return;
    }
    if (listen(fd, 8) != 0) {
        close(fd);
        unlink(g_test_channel_path);
        return;
    }
    int flags = fcntl(fd, F_GETFL, 0);
    if (flags >= 0) (void)fcntl(fd, F_SETFL, flags | O_NONBLOCK);
    g_test_channel_fd = fd;
    g_test_channel_source = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)fd, 0, dispatch_get_main_queue());
    if (g_test_channel_source == nil) {
        close(fd);
        g_test_channel_fd = -1;
        unlink(g_test_channel_path);
        return;
    }
    dispatch_source_set_event_handler(g_test_channel_source, ^{
        for (;;) {
            int cfd = accept(g_test_channel_fd, NULL, NULL);
            if (cfd < 0) break;
            int cflags = fcntl(cfd, F_GETFL, 0);
            if (cflags >= 0) (void)fcntl(cfd, F_SETFL, cflags & ~O_NONBLOCK);
            char buf[2048];
            ssize_t n = read(cfd, buf, sizeof(buf) - 1);
            close(cfd);
            if (n <= 0) continue;
            buf[n] = '\0';
            char *save = NULL;
            char *line = strtok_r(buf, "\n", &save);
            while (line != NULL) {
                scream_test_channel_line(line);
                line = strtok_r(NULL, "\n", &save);
            }
        }
    });
    dispatch_resume(g_test_channel_source);
    fprintf(stderr, "screamshot[gui]: test_channel ok=1 path=%s\n", g_test_channel_path);
}

int32_t scream_test_channel_send(const uint8_t *path, size_t path_len, const uint8_t *msg, size_t msg_len) {
    if (path == NULL || path_len == 0u || path_len >= 500u || msg == NULL) return 1;
    char p[512];
    memcpy(p, path, path_len);
    p[path_len] = '\0';
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return 2;
    int one = 1;
    (void)setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    if (strlen(p) >= sizeof(addr.sun_path)) {
        close(fd);
        return 3;
    }
    strncpy(addr.sun_path, p, sizeof(addr.sun_path) - 1);
    if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        close(fd);
        return 4;
    }
    ssize_t w = write(fd, msg, msg_len);
    close(fd);
    return (w == (ssize_t)msg_len) ? 0 : 5;
}

static int scream_test_mode(void) {
    const char *v = getenv("SCREAMSHOT_TEST_MODE");
    return (v != NULL && strcmp(v, "1") == 0) ? 1 : 0;
}

int32_t scream_is_dev_profile(void) {
    return scream_profile_dev();
}

int32_t scream_is_test_mode(void) {
    return scream_test_mode();
}

static void scream_force_activate(void) {
    if (scream_test_mode()) return;
    NSRunningApplication *selfApp = [NSRunningApplication currentApplication];
    if (selfApp != nil) {
        [selfApp activateWithOptions:NSApplicationActivateAllWindows];
    }
    [NSApp activateIgnoringOtherApps:YES];
}

static void scream_post_action(int32_t action);

int32_t scream_post_action_delayed(int32_t action, int32_t delay_ms) {
    if (delay_ms < 0) delay_ms = 0;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)delay_ms * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        scream_post_action(action);
    });
    return 0;
}

static void scream_post_action(int32_t action) {
    if (g_ui_host != 0u) {
        (void)blood_ui_post_event(g_ui_host, 11u, 0u, (int64_t)action, 0);
    }
}

int32_t scream_update_menu_state(int32_t has_image, int32_t can_prev, int32_t can_next) {
    g_menu_has_image = has_image;
    g_menu_can_prev = can_prev;
    g_menu_can_next = can_next;
    return 0;
}

int32_t scream_request_screen_recording(void) {
    @autoreleasepool {
        (void)CGRequestScreenCaptureAccess();
        NSURL *url = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"];
        if (url != nil) {
            [[NSWorkspace sharedWorkspace] openURL:url];
        }
        return 0;
    }
}

static id g_magnify_monitor = nil;

static void scream_install_magnify_monitor(void) {
    if (g_magnify_monitor != nil) return;
    g_magnify_monitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskMagnify handler:^NSEvent *(NSEvent *event) {
        if (g_ui_host == 0u) return event;
        double m = event.magnification;
        if (m == 0.0) return nil;
        int64_t b = (int64_t)llround(m * 1600.0);
        if (b == 0) b = m > 0.0 ? 1 : -1;
        (void)blood_ui_post_event(g_ui_host, 6u, 1u | 0x00400000u, 0, b);
        return nil;
    }];
}

void scream_set_ui_host(uint64_t host) {
    g_ui_host = host;
    scream_set_min_size(1400u, 900u);
    scream_install_magnify_monitor();
}

void scream_resize_window(uint32_t w_pt, uint32_t h_pt) {
    if (g_ui_host != 0u) {
        scream_set_min_size(w_pt, h_pt);
        blood_ui_set_logical_size(g_ui_host, w_pt, h_pt);
        (void)blood_ui_post_event(g_ui_host, 2u, 0u, (int64_t)w_pt * 16, (int64_t)h_pt * 16);
    }
}

static NSWindow *scream_main_window(void) {
    for (NSWindow *w in [NSApp windows]) {
        if ([w isKindOfClass:[NSPanel class]]) continue;
        if (w.title != nil && [w.title hasPrefix:@"Screamshot"]) return w;
    }
    return nil;
}

static const CGFloat SCREAM_EDITOR_MIN_W = 1060.0;
static const CGFloat SCREAM_EDITOR_MIN_H = 600.0;

static void scream_set_min_size(uint32_t w_pt, uint32_t h_pt) {
    NSWindow *w = scream_main_window();
    if (w != nil) w.contentMinSize = NSMakeSize(MIN((CGFloat)w_pt, SCREAM_EDITOR_MIN_W), MIN((CGFloat)h_pt, SCREAM_EDITOR_MIN_H));
}

static NSUInteger g_pull_generation = 0u;

static void scream_pull_main_to_active_space(void) {
    NSWindow *w = scream_main_window();
    if (w == nil || (w.styleMask & NSWindowStyleMaskFullScreen) != 0) return;
    if (!w.isOnActiveSpace || [NSApp isHidden]) [w orderOut:nil];
    w.collectionBehavior |= NSWindowCollectionBehaviorMoveToActiveSpace;
    NSUInteger generation = ++g_pull_generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 600 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (generation == g_pull_generation) w.collectionBehavior &= ~NSWindowCollectionBehaviorMoveToActiveSpace;
    });
}

static BOOL scream_shows_window_here(void) {
    if ([NSApp isHidden]) return NO;
    for (NSWindow *w in [NSApp windows]) {
        if (w.title != nil && [w.title hasPrefix:@"Item-"]) continue;
        if (w.isVisible && w.isOnActiveSpace && w.alphaValue > 0.0) return YES;
    }
    return NO;
}

int32_t scream_step_aside(void) {
    @autoreleasepool {
        if (scream_test_mode() || !scream_shows_window_here()) return 0;
        int32_t state = [NSApp isActive] ? 3 : 1;
        for (NSWindow *w in [NSApp windows]) w.animationBehavior = NSWindowAnimationBehaviorNone;
        [NSApp hide:nil];
        for (int i = 0; i < 40 && (![NSApp isHidden] || [NSApp isActive]); i++) {
            [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
        }
        return state;
    }
}

void scream_step_back(int32_t state) {
    if ((state & 1) == 0) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        [NSApp unhideWithoutActivation];
        if ((state & 2) != 0 && scream_shows_window_here()) scream_force_activate();
    });
}

int32_t scream_set_main_visible(int32_t visible) {
    @autoreleasepool {
        if (scream_test_mode()) {
            if (visible && getenv("SCREAMSHOT_TEST_SHOW") != NULL) {
                NSRunningApplication *prev = [[NSWorkspace sharedWorkspace] frontmostApplication];
                pid_t prevPid = prev != nil ? prev.processIdentifier : -1;
                (void)blood_ui_set_visible(g_ui_host, 1u);
                for (NSWindow *w in [NSApp windows]) {
                    NSString *t = w.title != nil ? w.title : @"";
                    if (![t hasPrefix:@"Item-"]) [w orderFront:nil];
                }
                if (prev != nil && prevPid != getpid()) {
                    [prev activateWithOptions:NSApplicationActivateAllWindows];
                }
            }
            return 0;
        }
        uint64_t ok = 1u;
        if (!visible) {
            for (NSWindow *w in [NSApp windows]) w.animationBehavior = NSWindowAnimationBehaviorNone;
        } else {
            scream_pull_main_to_active_space();
        }
        if (g_ui_host != 0u) {
            ok = blood_ui_set_visible(g_ui_host, visible ? 1u : 0u);
        }
        if (scream_test_mode()) {
            return ok == 1u ? 0 : 1;
        }
        if (!visible) {
            [NSApp hide:nil];
            [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
        } else {
            scream_install_window_delegate();
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                [NSApp unhide:nil];
                if (g_picker_active) return;
                scream_force_activate();
                for (NSWindow *w in [NSApp windows]) {
                    NSString *t = w.title != nil ? w.title : @"";
                    if (![t hasPrefix:@"Item-"]) [w orderFront:nil];
                }
                for (NSWindow *w in [NSApp windows]) {
                    if (w.title != nil && [w.title hasPrefix:@"Screamshot"]) [w makeKeyAndOrderFront:nil];
                }
            });
        }
        return ok == 1u ? 0 : 1;
    }
}

void scream_activate_app(void) {
    @autoreleasepool {
        scream_force_activate();
    }
}


@interface ScreamMenuTarget : NSObject
- (void)menuAction:(id)sender;
@end
@implementation ScreamMenuTarget
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    NSInteger tag = item.tag;
    if (tag == SCREAM_ACTION_PREV_CAPTURE) return g_menu_can_prev != 0;
    if (tag == SCREAM_ACTION_NEXT_CAPTURE) return g_menu_can_next != 0;
    if (tag == SCREAM_ACTION_SAVE || tag == SCREAM_ACTION_SAVE_AS || tag == SCREAM_ACTION_COPY_IMAGE || tag == SCREAM_ACTION_PIN || tag == SCREAM_ACTION_OCR || tag == SCREAM_ACTION_REMOVE_BG) {
        return g_menu_has_image != 0;
    }
    return YES;
}
- (void)menuAction:(id)sender {
    NSInteger tag = [(NSMenuItem *)sender tag];
    if (tag == SCREAM_ACTION_QUIT) {
        [NSApp terminate:nil];
        return;
    }
    scream_post_action((int32_t)tag);
}
@end

static NSMenuItem *scream_menu_item(NSMenu *menu, NSString *title, NSInteger tag, NSString *key, NSEventModifierFlags mods) {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:@selector(menuAction:) keyEquivalent:key ? key : @""];
    item.target = g_menu_target;
    item.tag = tag;
    if (key != nil) item.keyEquivalentModifierMask = mods;
    [menu addItem:item];
    return item;
}

@interface ScreamUrlHandler : NSObject
- (void)handleGetURLEvent:(NSAppleEventDescriptor *)event withReplyEvent:(NSAppleEventDescriptor *)reply;
@end
@implementation ScreamUrlHandler
- (void)handleGetURLEvent:(NSAppleEventDescriptor *)event withReplyEvent:(NSAppleEventDescriptor *)reply {
    (void)reply;
    NSString *url = [[event paramDescriptorForKeyword:keyDirectObject] stringValue];
    if (url == nil) return;
    if (g_pending_url != NULL) { free(g_pending_url); g_pending_url = NULL; }
    g_pending_url = strdup(url.UTF8String);
    if (g_pending_url != NULL) scream_post_action(SCREAM_ACTION_URL);
}
@end

static void scream_rename_menu_item(NSMenu *menu, NSString *old_title, NSString *new_title) {
    for (NSMenuItem *it in menu.itemArray) {
        if (it.title != nil && [it.title isEqualToString:old_title]) {
            it.title = new_title;
        }
    }
}

static void scream_localize_system_menus(void) {
    NSMenu *bar = [NSApp mainMenu];
    if (bar == nil) return;
    for (NSMenuItem *top in bar.itemArray) {
        NSMenu *sub = top.submenu;
        if (sub == nil) continue;
        NSString *name = sub.title.length > 0 ? sub.title : top.title;
        if (name == nil) continue;
        if ([name isEqualToString:@"Edit"]) {
            top.title = @"編集";
            sub.title = @"編集";
            scream_rename_menu_item(sub, @"Undo", @"元に戻す");
            scream_rename_menu_item(sub, @"Redo", @"やり直す");
            scream_rename_menu_item(sub, @"Cut", @"カット");
            scream_rename_menu_item(sub, @"Copy", @"コピー");
            scream_rename_menu_item(sub, @"Paste", @"ペースト");
            scream_rename_menu_item(sub, @"Select All", @"すべてを選択");
        } else if ([name isEqualToString:@"View"]) {
            top.title = @"表示";
            sub.title = @"表示";
            scream_rename_menu_item(sub, @"Enter Full Screen", @"フルスクリーンにする");
        } else if ([name isEqualToString:@"Window"]) {
            top.title = @"ウインドウ";
            sub.title = @"ウインドウ";
            scream_rename_menu_item(sub, @"Minimize", @"しまう");
            scream_rename_menu_item(sub, @"Zoom", @"拡大/縮小");
            scream_rename_menu_item(sub, @"Close", @"閉じる");
            scream_rename_menu_item(sub, @"Close Window", @"ウインドウを閉じる");
        } else {
            scream_rename_menu_item(sub, @"Hide Screamshot", @"Screamshot を隠す");
            scream_rename_menu_item(sub, @"Hide Others", @"ほかを隠す");
            scream_rename_menu_item(sub, @"Show All", @"すべてを表示");
            scream_rename_menu_item(sub, @"Quit Screamshot", @"Screamshot を終了");
        }
    }
}

static void scream_add_capture_actions(NSMenu *menu) {
    scream_menu_item(menu, @"フルスクリーン撮影", SCREAM_ACTION_FULLSCREEN, nil, 0);
    scream_menu_item(menu, @"範囲を撮影…", SCREAM_ACTION_AREA, nil, 0);
    scream_menu_item(menu, @"ウインドウを撮影…", SCREAM_ACTION_WINDOW, nil, 0);
    scream_menu_item(menu, @"スクロール撮影…", SCREAM_ACTION_SCROLL, nil, 0);
    scream_menu_item(menu, @"遅延撮影", SCREAM_ACTION_DELAYED, nil, 0);
    scream_menu_item(menu, @"前回の範囲を再撮影", SCREAM_ACTION_REPEAT, nil, 0);
    [menu addItem:[NSMenuItem separatorItem]];
    scream_menu_item(menu, @"前の撮影", SCREAM_ACTION_PREV_CAPTURE, nil, 0);
    scream_menu_item(menu, @"次の撮影", SCREAM_ACTION_NEXT_CAPTURE, nil, 0);
    [menu addItem:[NSMenuItem separatorItem]];
    scream_menu_item(menu, @"画像を開く…", SCREAM_ACTION_OPEN, nil, 0);
    scream_menu_item(menu, @"クリップボードから読み込む", SCREAM_ACTION_LOAD_CLIPBOARD, nil, 0);
    scream_menu_item(menu, @"保存", SCREAM_ACTION_SAVE, nil, 0);
    scream_menu_item(menu, @"名前を付けて保存…", SCREAM_ACTION_SAVE_AS, nil, 0);
    scream_menu_item(menu, @"画像をコピー", SCREAM_ACTION_COPY_IMAGE, nil, 0);
    scream_menu_item(menu, @"画像をピン留め", SCREAM_ACTION_PIN, nil, 0);
    scream_menu_item(menu, @"OCR / QR 読み取り", SCREAM_ACTION_OCR, nil, 0);
    scream_menu_item(menu, @"背景を透明化", SCREAM_ACTION_REMOVE_BG, nil, 0);
    [menu addItem:[NSMenuItem separatorItem]];
    scream_menu_item(menu, @"設定…", SCREAM_ACTION_SETTINGS, nil, 0);
    scream_menu_item(menu, @"画面収録の権限を確認…", SCREAM_ACTION_REQUEST_PERMISSION, nil, 0);
}

@interface ScreamAppDelegate : NSObject <NSApplicationDelegate>
@property (nonatomic, strong) id inner;
- (NSMenu *)applicationDockMenu:(NSApplication *)sender;
- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)flag;
@end
@implementation ScreamAppDelegate
- (BOOL)respondsToSelector:(SEL)sel {
    if (sel == @selector(applicationDockMenu:)) return YES;
    if (sel == @selector(applicationShouldHandleReopen:hasVisibleWindows:)) return YES;
    if (sel == @selector(applicationShouldTerminate:)) return YES;
    return [super respondsToSelector:sel] || [self.inner respondsToSelector:sel];
}
- (id)forwardingTargetForSelector:(SEL)sel {
    if ([self.inner respondsToSelector:sel]) return self.inner;
    return [super forwardingTargetForSelector:sel];
}
- (NSMenu *)applicationDockMenu:(NSApplication *)sender {
    (void)sender;
    return g_dock_menu;
}
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    g_quitting = YES;
    if ([self.inner respondsToSelector:@selector(applicationShouldTerminate:)]) {
        return [self.inner applicationShouldTerminate:sender];
    }
    return NSTerminateNow;
}
- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)flag {
    (void)sender;
    (void)flag;
    scream_post_action(SCREAM_ACTION_REOPEN);
    return YES;
}
@end

@interface ScreamCloseDelegate : NSObject
@property (nonatomic, strong) id inner;
- (BOOL)windowShouldClose:(NSWindow *)sender;
@end
@implementation ScreamCloseDelegate
- (BOOL)respondsToSelector:(SEL)sel {
    if (sel == @selector(windowShouldClose:)) return YES;
    return [super respondsToSelector:sel] || [self.inner respondsToSelector:sel];
}
- (id)forwardingTargetForSelector:(SEL)sel {
    if ([self.inner respondsToSelector:sel]) return self.inner;
    return [super forwardingTargetForSelector:sel];
}
- (BOOL)windowShouldClose:(NSWindow *)sender {
    (void)sender;
    if (g_quitting) return YES;
    scream_set_main_visible(0);
    scream_post_action(SCREAM_ACTION_HIDE_TO_LAUNCHER);
    return NO;
}
@end

@interface ScreamWindowDelegate : ScreamCloseDelegate
@end
@implementation ScreamWindowDelegate
@end

static void scream_install_window_delegate(void) {
    if (g_window_delegate != nil) return;
    for (NSWindow *w in [NSApp windows]) {
        if ([w isKindOfClass:[NSPanel class]]) continue;
        id inner = w.delegate;
        if (inner == nil) continue;
        if ([inner isKindOfClass:[ScreamWindowDelegate class]]) {
            g_window_delegate = inner;
            return;
        }
        ScreamWindowDelegate *d = [[ScreamWindowDelegate alloc] init];
        d.inner = inner;
        g_window_delegate = d;
        w.delegate = d;
        return;
    }
}

static void scream_install_capture_menu(void) {
    if (g_capture_menu_installed) return;
    NSMenu *bar = [NSApp mainMenu];
    if (bar == nil) return;
    NSMenu *cap = [[NSMenu alloc] initWithTitle:@"撮影"];
    scream_add_capture_actions(cap);
    NSMenuItem *top = [[NSMenuItem alloc] initWithTitle:@"撮影" action:nil keyEquivalent:@""];
    top.submenu = cap;
    NSInteger insert_at = bar.numberOfItems;
    for (NSInteger i = 0; i < bar.numberOfItems; i++) {
        NSMenuItem *it = [bar itemAtIndex:i];
        NSString *t = it.submenu.title != nil ? it.submenu.title : it.title;
        if (t != nil && ([t isEqualToString:@"表示"] || [t isEqualToString:@"View"])) {
            insert_at = i;
            break;
        }
    }
    [bar insertItem:top atIndex:insert_at];
    g_capture_menu_installed = 1;
}

int32_t scream_install_app(void) {
    @autoreleasepool {
        if (scream_profile_dev()) {
            [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
            scream_install_window_delegate();
            if (scream_test_mode()) scream_test_channel_start();
            return 0;
        }
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        scream_localize_system_menus();
        if (g_status_item == nil) {
            g_menu_target = [[ScreamMenuTarget alloc] init];
            g_status_item = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
            NSStatusBarButton *button = g_status_item.button;
            button.toolTip = @"Screamshot — スクリーンショットと注釈";
            NSImage *icon = [[NSBundle mainBundle] imageForResource:@"menubar"];
            if (icon == nil) {
                icon = [NSImage imageWithSystemSymbolName:@"camera.viewfinder" accessibilityDescription:@"Screamshot"];
            }
            if (icon != nil) {
                [icon setTemplate:YES];
                icon.accessibilityDescription = @"Screamshot";
                button.image = icon;
                button.imageScaling = NSImageScaleNone;
            } else {
                button.title = @"S";
            }
            g_status_menu = [[NSMenu alloc] initWithTitle:@"Screamshot"];
            scream_menu_item(g_status_menu, @"フルスクリーン撮影", SCREAM_ACTION_FULLSCREEN, nil, 0);
            scream_menu_item(g_status_menu, @"範囲を撮影…", SCREAM_ACTION_AREA, nil, 0);
            scream_menu_item(g_status_menu, @"ウインドウを撮影…", SCREAM_ACTION_WINDOW, nil, 0);
            scream_menu_item(g_status_menu, @"スクロール撮影…", SCREAM_ACTION_SCROLL, nil, 0);
            scream_menu_item(g_status_menu, @"遅延撮影", SCREAM_ACTION_DELAYED, nil, 0);
            scream_menu_item(g_status_menu, @"前回の範囲を再撮影", SCREAM_ACTION_REPEAT, nil, 0);
            [g_status_menu addItem:[NSMenuItem separatorItem]];
            scream_menu_item(g_status_menu, @"前の撮影", SCREAM_ACTION_PREV_CAPTURE, nil, 0);
            scream_menu_item(g_status_menu, @"次の撮影", SCREAM_ACTION_NEXT_CAPTURE, nil, 0);
            [g_status_menu addItem:[NSMenuItem separatorItem]];
            scream_menu_item(g_status_menu, @"画像を開く…", SCREAM_ACTION_OPEN, @"o", NSEventModifierFlagCommand);
            scream_menu_item(g_status_menu, @"クリップボードから読み込む", SCREAM_ACTION_LOAD_CLIPBOARD, @"L", NSEventModifierFlagCommand | NSEventModifierFlagShift);
            scream_menu_item(g_status_menu, @"保存", SCREAM_ACTION_SAVE, @"s", NSEventModifierFlagCommand);
            scream_menu_item(g_status_menu, @"名前を付けて保存…", SCREAM_ACTION_SAVE_AS, @"S", NSEventModifierFlagCommand | NSEventModifierFlagShift);
            scream_menu_item(g_status_menu, @"画像をコピー", SCREAM_ACTION_COPY_IMAGE, @"c", NSEventModifierFlagCommand);
            scream_menu_item(g_status_menu, @"画像をピン留め", SCREAM_ACTION_PIN, nil, 0);
            scream_menu_item(g_status_menu, @"OCR / QR 読み取り", SCREAM_ACTION_OCR, nil, 0);
            scream_menu_item(g_status_menu, @"背景を透明化", SCREAM_ACTION_REMOVE_BG, nil, 0);
            [g_status_menu addItem:[NSMenuItem separatorItem]];
            scream_menu_item(g_status_menu, @"設定…", SCREAM_ACTION_SETTINGS, @",", NSEventModifierFlagCommand);
            [g_status_menu addItem:[NSMenuItem separatorItem]];
            scream_menu_item(g_status_menu, @"Screamshot を終了", SCREAM_ACTION_QUIT, @"q", NSEventModifierFlagCommand);
            g_status_item.menu = g_status_menu;
            scream_install_capture_menu();
            g_dock_menu = [[NSMenu alloc] initWithTitle:@"Screamshot"];
            scream_add_capture_actions(g_dock_menu);
            id currentDelegate = NSApp.delegate;
            if (![currentDelegate isKindOfClass:[ScreamAppDelegate class]]) {
                g_app_delegate = [[ScreamAppDelegate alloc] init];
                ((ScreamAppDelegate *)g_app_delegate).inner = currentDelegate;
                [NSApp setDelegate:g_app_delegate];
            }
        }
        scream_install_window_delegate();
        if (g_url_handler == nil) {
            g_url_handler = [[ScreamUrlHandler alloc] init];
            [[NSAppleEventManager sharedAppleEventManager] setEventHandler:g_url_handler
                                                               andSelector:@selector(handleGetURLEvent:withReplyEvent:)
                                                             forEventClass:kInternetEventClass
                                                                andEventID:kAEGetURL];
        }
    }
    return 0;
}


static OSStatus scream_hotkey_cb(EventHandlerCallRef next, EventRef event, void *user_data) {
    (void)next; (void)user_data;
    EventHotKeyID hk;
    if (GetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID, NULL, sizeof(hk), NULL, &hk) == noErr) {
        if (hk.id >= 1u && hk.id <= 4u && !g_picker_active) scream_post_action((int32_t)hk.id);
    }
    return noErr;
}

int32_t scream_unregister_hotkey(int32_t slot) {
    if (slot < 1 || slot > 4) return 1;
    if (g_hotkey_refs[slot] != NULL) {
        UnregisterEventHotKey(g_hotkey_refs[slot]);
        g_hotkey_refs[slot] = NULL;
    }
    return 0;
}

static BOOL g_recording = NO;
static IMP g_next_event_imp = NULL;
static id g_record_resign_observer = nil;
static uint64_t g_record_key = 0u;
static uint64_t g_record_mods = 0u;

static uint64_t scream_carbon_mods(NSEventModifierFlags f) {
    uint64_t m = 0u;
    if (f & NSEventModifierFlagCommand) m |= cmdKey;
    if (f & NSEventModifierFlagShift) m |= shiftKey;
    if (f & NSEventModifierFlagOption) m |= optionKey;
    if (f & NSEventModifierFlagControl) m |= controlKey;
    return m;
}

static NSEvent *scream_record_event(NSEvent *event) {
    if (event.type == NSEventTypeLeftMouseDown || event.type == NSEventTypeRightMouseDown) {
        scream_post_action(SCREAM_ACTION_HOTKEY_RECORD_CANCEL);
        return event;
    }
    uint64_t mods = scream_carbon_mods(event.modifierFlags) << 8;
    if (event.type == NSEventTypeKeyDown) {
        if (event.isARepeat) return nil;
        g_record_key = ((uint64_t)2u << 32) | mods | (uint64_t)(event.keyCode & 0xffu);
    } else if (event.type == NSEventTypeFlagsChanged) {
        g_record_mods = ((uint64_t)1u << 32) | mods;
    } else {
        return event.type == NSEventTypeKeyUp ? nil : event;
    }
    scream_post_action(SCREAM_ACTION_HOTKEY_RECORDED);
    return nil;
}

static NSEvent *scream_next_event(id self, SEL cmd, NSEventMask mask, NSDate *until, NSRunLoopMode mode, BOOL dequeue) {
    NSEvent *event = ((NSEvent *(*)(id, SEL, NSEventMask, NSDate *, NSRunLoopMode, BOOL))g_next_event_imp)(self, cmd, mask, until, mode, dequeue);
    return g_recording && dequeue && event != nil ? scream_record_event(event) : event;
}

int32_t scream_hotkey_record(int32_t enabled) {
    g_record_key = 0u;
    g_record_mods = 0u;
    g_recording = NO;
    if (g_record_resign_observer != nil) {
        [[NSNotificationCenter defaultCenter] removeObserver:g_record_resign_observer];
        g_record_resign_observer = nil;
    }
    if (!enabled) return 0;
    if (g_next_event_imp == NULL) {
        Method m = class_getInstanceMethod([NSApplication class], @selector(nextEventMatchingMask:untilDate:inMode:dequeue:));
        if (m == NULL) return 1;
        g_next_event_imp = method_setImplementation(m, (IMP)scream_next_event);
    }
    g_recording = YES;
    g_record_resign_observer = [[NSNotificationCenter defaultCenter] addObserverForName:NSApplicationDidResignActiveNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        (void)note;
        scream_post_action(SCREAM_ACTION_HOTKEY_RECORD_CANCEL);
    }];
    return 0;
}

uint64_t scream_take_recorded_hotkey(void) {
    uint64_t v = g_record_key != 0u ? g_record_key : g_record_mods;
    if (g_record_key != 0u) g_record_key = 0u;
    else g_record_mods = 0u;
    return v;
}

int32_t scream_register_hotkey(int32_t slot, uint32_t key_code, uint32_t carbon_mods) {
    if (slot < 1 || slot > 4) return 1;
    if (g_hotkey_handler == NULL) {
        EventTypeSpec spec = { kEventClassKeyboard, kEventHotKeyPressed };
        if (InstallApplicationEventHandler(scream_hotkey_cb, 1, &spec, NULL, &g_hotkey_handler) != noErr) return 1;
    }
    (void)scream_unregister_hotkey(slot);
    EventHotKeyID hkid = { 'ScreamHK', (UInt32)slot };
    if (RegisterEventHotKey((UInt32)key_code, (UInt32)carbon_mods, hkid, GetApplicationEventTarget(), 0, &g_hotkey_refs[slot]) != noErr) {
        return 1;
    }
    return 0;
}


int64_t scream_take_url(uint8_t *out, size_t out_len) {
    if (g_pending_url == NULL) return 0;
    size_t need = strlen(g_pending_url);
    if (out == NULL || out_len < need) return (int64_t)need;
    memcpy(out, g_pending_url, need);
    free(g_pending_url);
    g_pending_url = NULL;
    return (int64_t)need;
}


@interface ScreamPinCloseButton : NSButton
@end
@implementation ScreamPinCloseButton
- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    NSRect circle = NSInsetRect(self.bounds, 1.0, 1.0);
    [[NSColor colorWithCalibratedWhite:0.0 alpha:(self.isHighlighted ? 0.82 : 0.62)] setFill];
    [[NSBezierPath bezierPathWithOvalInRect:circle] fill];
    [[NSColor colorWithCalibratedWhite:1.0 alpha:0.28] setStroke];
    NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:circle];
    ring.lineWidth = 1.0;
    [ring stroke];
    CGFloat cx = NSMidX(self.bounds);
    CGFloat cy = NSMidY(self.bounds);
    CGFloat r = 4.2;
    NSBezierPath *p = [NSBezierPath bezierPath];
    p.lineWidth = 1.9;
    p.lineCapStyle = NSLineCapStyleRound;
    [p moveToPoint:NSMakePoint(cx - r, cy - r)];
    [p lineToPoint:NSMakePoint(cx + r, cy + r)];
    [p moveToPoint:NSMakePoint(cx + r, cy - r)];
    [p lineToPoint:NSMakePoint(cx - r, cy + r)];
    [[NSColor whiteColor] setStroke];
    [p stroke];
}
@end

@interface ScreamPinView : NSView
@property (nonatomic, strong) NSImage *pinImage;
@property (nonatomic) NSPoint lastMouse;
@end
@implementation ScreamPinView
- (BOOL)acceptsFirstMouse:(NSEvent *)event { (void)event; return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)isOpaque { return NO; }
- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    [[NSColor clearColor] setFill];
    NSRectFill(self.bounds);
    [_pinImage drawInRect:self.bounds fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
}
- (void)mouseDown:(NSEvent *)event {
    (void)event;
    [self.window makeFirstResponder:self];
    _lastMouse = [NSEvent mouseLocation];
}
- (void)mouseDragged:(NSEvent *)event {
    (void)event;
    NSPoint p = [NSEvent mouseLocation];
    NSRect f = self.window.frame;
    f.origin.x += p.x - _lastMouse.x;
    f.origin.y += p.y - _lastMouse.y;
    _lastMouse = p;
    [self.window setFrameOrigin:f.origin];
}
- (void)scrollWheel:(NSEvent *)event {
    CGFloat dy = event.scrollingDeltaY;
    if (event.hasPreciseScrollingDeltas) dy *= 0.15;
    CGFloat factor = 1.0 + dy * 0.08;
    if (factor < 0.5) factor = 0.5;
    if (factor > 1.5) factor = 1.5;
    NSRect f = self.window.frame;
    NSImage *img = _pinImage;
    CGFloat aspect = img.size.width > 0.0 ? img.size.height / img.size.width : 1.0;
    CGFloat nw = f.size.width * factor;
    CGFloat nh = nw * aspect;
    if (nw < 80.0) { nw = 80.0; nh = nw * aspect; }
    if (nw > 2400.0) { nw = 2400.0; nh = nw * aspect; }
    NSRect nf = NSMakeRect(f.origin.x, f.origin.y + (f.size.height - nh), nw, nh);
    [self.window setFrame:nf display:YES animate:NO];
}
- (void)keyDown:(NSEvent *)event {
    if (event.keyCode == 53u) {
        [self.window performClose:nil];
        return;
    }
    [super keyDown:event];
}
- (void)pinCloseAction:(id)sender {
    (void)sender;
    [self.window performClose:nil];
}
- (void)pinCloseAllAction:(id)sender {
    (void)sender;
    scream_close_all_pins();
}
- (NSMenu *)menuForEvent:(NSEvent *)event {
    (void)event;
    NSMenu *m = [[NSMenu alloc] initWithTitle:@""];
    NSMenuItem *close = [[NSMenuItem alloc] initWithTitle:@"閉じる" action:@selector(pinCloseAction:) keyEquivalent:@"w"];
    close.keyEquivalentModifierMask = NSEventModifierFlagCommand;
    close.target = self;
    [m addItem:close];
    NSMenuItem *all = [[NSMenuItem alloc] initWithTitle:@"すべてのピンを閉じる" action:@selector(pinCloseAllAction:) keyEquivalent:@""];
    all.target = self;
    [m addItem:all];
    return m;
}
@end

@interface ScreamPinWindow : NSWindow
@property (nonatomic) NSInteger pinId;
- (void)scream_closePin;
@end
@implementation ScreamPinWindow
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return NO; }
- (BOOL)isClosable { return YES; }
- (void)scream_closePin {
    if (g_pins == nil || ![g_pins containsObject:self]) return;
    [g_pins removeObject:self];
    [self orderOut:nil];
    fprintf(stderr, "screamshot[pin]: close id=%ld remaining=%lu\n", (long)self.pinId, (unsigned long)g_pins.count);
}
- (void)performClose:(id)sender {
    (void)sender;
    [self scream_closePin];
}
- (void)close {
    [self scream_closePin];
}
- (void)keyDown:(NSEvent *)event {
    if (event.keyCode == 53u) {
        [self scream_closePin];
        return;
    }
    [super keyDown:event];
}
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if (event.type == NSEventTypeKeyDown) {
        NSString *chars = event.charactersIgnoringModifiers.lowercaseString;
        NSEventModifierFlags mods = event.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask;
        if ((mods & NSEventModifierFlagCommand) && [chars isEqualToString:@"w"] &&
            !(mods & (NSEventModifierFlagShift | NSEventModifierFlagOption | NSEventModifierFlagControl))) {
            [self scream_closePin];
            return YES;
        }
        if (event.keyCode == 53u && mods == 0) {
            [self scream_closePin];
            return YES;
        }
    }
    return [super performKeyEquivalent:event];
}
@end

static void scream_close_all_pins(void) {
    if (g_pins == nil || g_pins.count == 0u) return;
    NSArray *pins = [g_pins copy];
    for (NSWindow *w in pins) {
        if ([w isKindOfClass:[ScreamPinWindow class]]) [(ScreamPinWindow *)w scream_closePin];
    }
}

static int64_t scream_pin_nsimage(NSImage *img) {
    if (img == nil || img.size.width <= 0.0 || img.size.height <= 0.0) return -1;
    if (g_pins == nil) g_pins = [[NSMutableArray alloc] init];
    CGFloat iw = img.size.width, ih = img.size.height;
    CGFloat maxSide = 520.0;
    CGFloat scale = 1.0;
    if (iw > maxSide || ih > maxSide) scale = maxSide / (iw > ih ? iw : ih);
    CGFloat w = iw * scale, h = ih * scale;
    NSScreen *screen = [NSScreen mainScreen];
    NSRect vf = screen != nil ? screen.visibleFrame : NSMakeRect(0, 0, 1440, 900);
    NSUInteger n = g_pins.count;
    CGFloat ox = vf.origin.x + 80.0 + 26.0 * (CGFloat)n;
    CGFloat oy = vf.origin.y + vf.size.height - h - 80.0 - 26.0 * (CGFloat)n;
    ScreamPinWindow *win = [[ScreamPinWindow alloc] initWithContentRect:NSMakeRect(ox, oy, w, h)
                                                      styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskClosable
                                                        backing:NSBackingStoreBuffered
                                                          defer:NO];
    g_pin_seq += 1;
    win.pinId = g_pin_seq;
    win.title = [NSString stringWithFormat:@"ピン #%ld", (long)g_pin_seq];
    if ([win respondsToSelector:@selector(setExcludedFromWindowsMenu:)]) [win setExcludedFromWindowsMenu:NO];
    win.opaque = NO;
    win.backgroundColor = [NSColor clearColor];
    win.hasShadow = YES;
    win.level = NSStatusWindowLevel;
    win.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
    win.releasedWhenClosed = NO;
    win.canHide = NO;
    ScreamPinView *view = [[ScreamPinView alloc] initWithFrame:NSMakeRect(0, 0, w, h)];
    view.pinImage = img;
    view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [view setAccessibilityLabel:@"ピン留めした画像"];
    CGFloat b = 24.0;
    ScreamPinCloseButton *closeBtn = [[ScreamPinCloseButton alloc] initWithFrame:NSMakeRect(w - b - 8.0, h - b - 8.0, b, b)];
    closeBtn.bordered = NO;
    closeBtn.bezelStyle = NSBezelStyleRegularSquare;
    closeBtn.title = @"";
    closeBtn.image = nil;
    closeBtn.target = view;
    closeBtn.action = @selector(pinCloseAction:);
    closeBtn.toolTip = @"閉じる（Esc / ⌘W）";
    [closeBtn setAccessibilityLabel:@"ピンを閉じる"];
    closeBtn.autoresizingMask = NSViewMinXMargin | NSViewMinYMargin;
    [view addSubview:closeBtn];
    win.contentView = view;
    [win makeKeyAndOrderFront:nil];
    [g_pins addObject:win];
    return (int64_t)g_pin_seq;
}

int64_t scream_app_icon_png(uint8_t *out, size_t out_len) {
    @autoreleasepool {
        NSString *path = [[NSBundle mainBundle] pathForResource:@"icon-1024-dev" ofType:@"png"];
        if (path == nil) path = [[NSBundle mainBundle] pathForResource:@"icon-1024" ofType:@"png"];
        if (path == nil) return -1;
        NSData *data = [NSData dataWithContentsOfFile:path];
        if (data == nil || data.length == 0u) return -1;
        if (out == NULL || out_len < data.length) return (int64_t)data.length;
        memcpy(out, data.bytes, data.length);
        return (int64_t)data.length;
    }
}

int64_t scream_pin_png(const uint8_t *png, size_t png_len) {
    @autoreleasepool {
        if (png == NULL || png_len == 0u) return -1;
        NSData *data = [NSData dataWithBytes:png length:png_len];
        NSImage *img = [[NSImage alloc] initWithData:data];
        return scream_pin_nsimage(img);
    }
}

int64_t scream_pin_rgba(const uint8_t *pixels, size_t pixels_len, uint32_t w, uint32_t h) {
    @autoreleasepool {
        if (pixels == NULL || w == 0u || h == 0u) return -1;
        size_t sw = (size_t)w;
        size_t sh = (size_t)h;
        if (sh > SIZE_MAX / 4u / sw) return -1;
        size_t need = sw * sh * 4u;
        if (pixels_len < need) return -1;
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes:NULL
                          pixelsWide:(NSInteger)sw
                          pixelsHigh:(NSInteger)sh
                       bitsPerSample:8
                     samplesPerPixel:4
                            hasAlpha:YES
                            isPlanar:NO
                      colorSpaceName:NSCalibratedRGBColorSpace
                        bitmapFormat:NSBitmapFormatAlphaNonpremultiplied
                         bytesPerRow:(NSInteger)(sw * 4u)
                        bitsPerPixel:32];
        if (rep == nil || rep.bitmapData == NULL) return -1;
        memcpy(rep.bitmapData, pixels, need);
        rep = [rep bitmapImageRepByRetaggingWithColorSpace:[NSColorSpace sRGBColorSpace]];
        if (rep == nil) return -1;
        NSImage *img = [[NSImage alloc] initWithSize:NSMakeSize((CGFloat)sw, (CGFloat)sh)];
        [img addRepresentation:rep];
        return scream_pin_nsimage(img);
    }
}



static CGPoint scream_cursor_point(void) {
    CGEventRef ev = CGEventCreate(NULL);
    if (ev == NULL) return CGPointMake(0.0, 0.0);
    CGPoint p = CGEventGetLocation(ev);
    CFRelease(ev);
    return p;
}

static pid_t scream_window_pid_at_point(CGPoint p) {
    CFArrayRef list = CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID);
    if (list == NULL) return 0;
    pid_t selfPid = getpid();
    pid_t found = 0;
    for (NSDictionary *info in (__bridge NSArray *)list) {
        NSNumber *layer = info[(id)kCGWindowLayer];
        if (layer.integerValue != 0) continue;
        NSNumber *owner = info[(id)kCGWindowOwnerPID];
        if (owner.intValue == selfPid) continue;
        NSDictionary *b = info[(id)kCGWindowBounds];
        CGRect r = CGRectMake([b[@"X"] doubleValue], [b[@"Y"] doubleValue], [b[@"Width"] doubleValue], [b[@"Height"] doubleValue]);
        if (r.size.width < 20.0 || r.size.height < 20.0) continue;
        if (CGRectContainsPoint(r, p)) { found = (pid_t)owner.intValue; break; }
    }
    CFRelease(list);
    return found;
}

int32_t scream_scroll_prepare(double x, double y) {
    @autoreleasepool {
        if (scream_test_mode()) {
            fprintf(stderr, "screamshot[gui]: scroll_prepare skipped=1 reason=test_mode\n");
            return 1;
        }
        CGPoint p = CGPointMake(x, y);
        CGWarpMouseCursorPosition(p);
        pid_t pid = scream_window_pid_at_point(p);
        [NSApp hide:nil];
        [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.18]];
        usleep(80000);
        if (pid > 0) {
            NSRunningApplication *app = [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
            if (app != nil) {
                [app activateWithOptions:NSApplicationActivateAllWindows | NSApplicationActivateIgnoringOtherApps];
            }
            AXUIElementRef ax = AXUIElementCreateApplication(pid);
            if (ax != NULL) {
                AXUIElementSetAttributeValue(ax, kAXFrontmostAttribute, kCFBooleanTrue);
                CFRelease(ax);
            }
        }
        [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.22]];
        CGEventRef mv = CGEventCreateMouseEvent(NULL, kCGEventMouseMoved, p, kCGMouseButtonLeft);
        if (mv != NULL) {
            CGEventPost(kCGHIDEventTap, mv);
            CFRelease(mv);
        }
        [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.06]];
        fprintf(stderr, "screamshot[gui]: scroll_prepare target_pid=%d cursor=%.0f,%.0f\n", (int)pid, p.x, p.y);
        return pid > 0 ? 0 : 1;
    }
}

int32_t scream_scroll_by_pixels(int32_t pixels) {
    if (pixels == 0) return 1;
    if (scream_test_mode()) return 1;
    CGEventSourceRef src = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
    CGEventRef ev = CGEventCreateScrollWheelEvent(src, kCGScrollEventUnitPixel, 1, -(int32_t)pixels);
    if (src != NULL) CFRelease(src);
    if (ev == NULL) return 1;
    CGEventRef here = CGEventCreate(NULL);
    if (here != NULL) {
        CGEventSetLocation(ev, CGEventGetLocation(here));
        CFRelease(here);
    }
    CGEventPost(kCGHIDEventTap, ev);
    CFRelease(ev);
    return 0;
}



static CGDirectDisplayID scream_ui_cursor_display(void) {
    CGDirectDisplayID did = CGMainDisplayID();
    CGEventRef ev = CGEventCreate(NULL);
    if (ev != NULL) {
        CGPoint p = CGEventGetLocation(ev);
        CFRelease(ev);
        CGDirectDisplayID ids[1] = { 0 };
        uint32_t count = 0;
        if (CGGetDisplaysWithPoint(p, 1, ids, &count) == kCGErrorSuccess && count > 0 && ids[0] != 0) did = ids[0];
    }
    return did;
}

static NSScreen *scream_screen_for_display(CGDirectDisplayID did) {
    for (NSScreen *s in [NSScreen screens]) {
        NSNumber *num = s.deviceDescription[@"NSScreenNumber"];
        if (num != nil && num.unsignedIntValue == did) return s;
    }
    return [NSScreen mainScreen];
}

static void scream_allow_background_cursor(BOOL allow) {
    typedef int (*ScreamConnectionFn)(void);
    typedef int (*ScreamSetPropertyFn)(int, int, CFStringRef, CFTypeRef);
    ScreamConnectionFn connection = (ScreamConnectionFn)dlsym(RTLD_DEFAULT, "CGSMainConnectionID");
    ScreamSetPropertyFn set_property = (ScreamSetPropertyFn)dlsym(RTLD_DEFAULT, "CGSSetConnectionProperty");
    if (connection == NULL || set_property == NULL) return;
    int cid = connection();
    (void)set_property(cid, cid, CFSTR("SetsCursorInBackground"), allow ? kCFBooleanTrue : kCFBooleanFalse);
}

@interface ScreamPickerPanel : NSPanel
@end
@implementation ScreamPickerPanel
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return NO; }
@end

@interface ScreamPickerView : NSView
@property (nonatomic) double imgW;
@property (nonatomic) double imgH;
@property (nonatomic) double dispX;
@property (nonatomic) double dispY;
@property (nonatomic) double dispW;
@property (nonatomic) double dispH;
@property (nonatomic) double scaleX;
@property (nonatomic) double scaleY;
@property (nonatomic) int32_t mode;
@property (nonatomic) BOOL dragging;
@property (nonatomic) BOOL hasSelection;
@property (nonatomic) BOOL confirmed;
@property (nonatomic) BOOL cancelled;
@property (nonatomic) uint32_t selWindowID;
@property (nonatomic) double selX;
@property (nonatomic) double selY;
@property (nonatomic) double selW;
@property (nonatomic) double selH;
@property (nonatomic) double startX;
@property (nonatomic) double startY;
@end

@implementation ScreamPickerView
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { (void)event; return YES; }

- (NSPoint)imagePoint:(NSPoint)p {
    double x = p.x * _scaleX;
    double y = p.y * _scaleY;
    if (x < 0.0) x = 0.0;
    if (y < 0.0) y = 0.0;
    if (x > _imgW) x = _imgW;
    if (y > _imgH) y = _imgH;
    return NSMakePoint(x, y);
}

- (BOOL)windowRectAtPoint:(CGPoint)p rect:(NSRect *)rect windowID:(uint32_t *)windowID {
    if (windowID != NULL) *windowID = 0u;
    CFArrayRef list = CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID);
    if (list == NULL) return NO;
    pid_t selfPid = getpid();
    uint32_t pickerNum = self.window != nil ? (uint32_t)self.window.windowNumber : 0u;
    BOOL found = NO;
    for (NSDictionary *info in (__bridge NSArray *)list) {
        NSNumber *layer = info[(id)kCGWindowLayer];
        if (layer.integerValue != 0) continue;
        NSNumber *owner = info[(id)kCGWindowOwnerPID];
        NSNumber *num = info[(id)kCGWindowNumber];
        uint32_t wid = num != nil ? (uint32_t)num.unsignedIntValue : 0u;
        if (owner.intValue == selfPid && wid == pickerNum) continue;
        NSDictionary *b = info[(id)kCGWindowBounds];
        CGRect r = CGRectMake([b[@"X"] doubleValue], [b[@"Y"] doubleValue], [b[@"Width"] doubleValue], [b[@"Height"] doubleValue]);
        if (r.size.width < 20.0 || r.size.height < 20.0) continue;
        if (!CGRectContainsPoint(r, p)) continue;
        CGRect inter = CGRectIntersection(r, CGDisplayBounds(scream_ui_cursor_display()));
        if (CGRectIsNull(inter) || inter.size.width < 4.0 || inter.size.height < 4.0) continue;
        double x0 = (inter.origin.x - _dispX) * _scaleX;
        double y0 = (inter.origin.y - _dispY) * _scaleY;
        double x1 = (inter.origin.x + inter.size.width - _dispX) * _scaleX;
        double y1 = (inter.origin.y + inter.size.height - _dispY) * _scaleY;
        if (x0 < 0.0) x0 = 0.0;
        if (y0 < 0.0) y0 = 0.0;
        if (x1 > _imgW) x1 = _imgW;
        if (y1 > _imgH) y1 = _imgH;
        if (x1 - x0 < 2.0 || y1 - y0 < 2.0) continue;
        *rect = NSMakeRect(x0, y0, x1 - x0, y1 - y0);
        if (windowID != NULL) *windowID = wid;
        found = YES;
        break;
    }
    CFRelease(list);
    return found;
}

- (BOOL)windowRectUnderCursor:(NSRect *)rect windowID:(uint32_t *)windowID {
    return [self windowRectAtPoint:scream_cursor_point() rect:rect windowID:windowID];
}

- (void)testPickAtX:(double)x y:(double)y {
    if (_mode != 1 || _confirmed || _cancelled) return;
    NSRect r;
    uint32_t wid = 0u;
    if (![self windowRectAtPoint:CGPointMake(x, y) rect:&r windowID:&wid]) return;
    _selX = r.origin.x;
    _selY = r.origin.y;
    _selW = r.size.width;
    _selH = r.size.height;
    _selWindowID = wid;
    _hasSelection = YES;
    _confirmed = YES;
    [NSApp stopModal];
}

- (void)testPickRect:(NSRect)r {
    if (_mode != 0 || _confirmed || _cancelled) return;
    _selX = r.origin.x;
    _selY = r.origin.y;
    _selW = r.size.width;
    _selH = r.size.height;
    _hasSelection = YES;
    _confirmed = YES;
    [NSApp stopModal];
}

- (void)mouseDown:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    if (_mode == 1) {
        NSRect r;
        uint32_t wid = 0u;
        if ([self windowRectUnderCursor:&r windowID:&wid]) {
            _selX = r.origin.x; _selY = r.origin.y; _selW = r.size.width; _selH = r.size.height;
            _selWindowID = wid;
            _hasSelection = YES;
            _confirmed = YES;
            [NSApp stopModal];
        } else {
            NSBeep();
        }
        return;
    }
    NSPoint ip = [self imagePoint:p];
    _startX = ip.x;
    _startY = ip.y;
    _selX = ip.x; _selY = ip.y; _selW = 0.0; _selH = 0.0;
    _hasSelection = NO;
    _dragging = YES;
    [self setNeedsDisplay:YES];
}

- (void)mouseDragged:(NSEvent *)event {
    if (_mode != 0 || !_dragging) return;
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    NSPoint ip = [self imagePoint:p];
    double dx = ip.x - _startX;
    double dy = ip.y - _startY;
    if (([NSEvent modifierFlags] & NSEventModifierFlagShift) != 0) {
        double side = fabs(dx) > fabs(dy) ? fabs(dx) : fabs(dy);
        dx = dx >= 0.0 ? side : -side;
        dy = dy >= 0.0 ? side : -side;
    }
    double x0 = _startX, y0 = _startY, x1 = _startX + dx, y1 = _startY + dy;
    if (x0 > x1) { double t = x0; x0 = x1; x1 = t; }
    if (y0 > y1) { double t = y0; y0 = y1; y1 = t; }
    _selX = x0; _selY = y0; _selW = x1 - x0; _selH = y1 - y0;
    _hasSelection = _selW >= 1.0 && _selH >= 1.0;
    [self setNeedsDisplay:YES];
}

- (void)mouseUp:(NSEvent *)event {
    (void)event;
    if (_mode != 0) return;
    _dragging = NO;
    double vx = _scaleX > 0.0 ? _selW / _scaleX : 0.0;
    double vy = _scaleY > 0.0 ? _selH / _scaleY : 0.0;
    if (_hasSelection && vx >= 4.0 && vy >= 4.0) {
        _confirmed = YES;
        [NSApp stopModal];
        return;
    }
    _hasSelection = NO;
    [self setNeedsDisplay:YES];
}

- (void)refreshWindowHover {
    if (_mode != 1 || _confirmed) {
        _selWindowID = 0u;
        _hasSelection = NO;
        [self setNeedsDisplay:YES];
        return;
    }
    NSRect r;
    uint32_t wid = 0u;
    BOOL found = [self windowRectUnderCursor:&r windowID:&wid];
    if (found) {
        _selX = r.origin.x; _selY = r.origin.y; _selW = r.size.width; _selH = r.size.height;
        _selWindowID = wid;
        _hasSelection = YES;
    } else {
        _selWindowID = 0u;
        _hasSelection = NO;
    }
    [self setNeedsDisplay:YES];
}

- (void)mouseMoved:(NSEvent *)event {
    (void)event;
    [[self pickerCursor] set];
    [self refreshWindowHover];
}

- (NSCursor *)pickerCursor {
    return _mode == 1 ? [NSCursor pointingHandCursor] : [NSCursor crosshairCursor];
}

- (void)resetCursorRects {
    [self addCursorRect:self.bounds cursor:[self pickerCursor]];
}

- (void)keyDown:(NSEvent *)event {
    unsigned short kc = event.keyCode;
    if (kc == 0u && (([NSEvent modifierFlags] & NSEventModifierFlagCommand) != 0)) {
        _selX = 0.0;
        _selY = 0.0;
        _selW = _imgW;
        _selH = _imgH;
        _mode = 0;
        _selWindowID = 0u;
        _hasSelection = YES;
        _confirmed = YES;
        [self.window invalidateCursorRectsForView:self];
        [NSApp stopModal];
        return;
    }
    if (kc == 49u) {
        NSEventModifierFlags mods = [NSEvent modifierFlags] & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption);
        if (mods == 0u) {
            _mode = _mode == 1 ? 0 : 1;
            _selWindowID = 0u;
            _dragging = NO;
            _hasSelection = NO;
            _confirmed = NO;
            [self.window invalidateCursorRectsForView:self];
            [[self pickerCursor] set];
            [self refreshWindowHover];
            [self setNeedsDisplay:YES];
            return;
        }
    }
    if (_hasSelection && _selW > 0.0 && _selH > 0.0 && (kc == 123u || kc == 124u || kc == 125u || kc == 126u)) {
        if (_mode == 1) return;
        _selWindowID = 0u;
        NSEventModifierFlags flags = [NSEvent modifierFlags] & (NSEventModifierFlagShift | NSEventModifierFlagCommand);
        double step = (flags & NSEventModifierFlagShift) != 0 ? 10.0 : 1.0;
        BOOL resize = (flags & NSEventModifierFlagCommand) != 0;
        double dx = kc == 123u ? -step : (kc == 124u ? step : 0.0);
        double dy = kc == 125u ? step : (kc == 126u ? -step : 0.0);
        if (!resize) {
            _selX += dx;
            _selY += dy;
            if (_selX < 0.0) _selX = 0.0;
            if (_selY < 0.0) _selY = 0.0;
            if (_selX + _selW > _imgW) _selX = _imgW - _selW;
            if (_selY + _selH > _imgH) _selY = _imgH - _selH;
        } else {
            if (dx != 0.0) _selW += dx;
            if (dy != 0.0) _selH += dy;
            if (_selW < 1.0) _selW = 1.0;
            if (_selH < 1.0) _selH = 1.0;
            if (_selX + _selW > _imgW) _selW = _imgW - _selX;
            if (_selY + _selH > _imgH) _selH = _imgH - _selY;
            if (_selW < 1.0) _selW = 1.0;
            if (_selH < 1.0) _selH = 1.0;
        }
        [self setNeedsDisplay:YES];
        return;
    }
    if (kc == 53u) {
        _cancelled = YES;
        [NSApp stopModal];
        return;
    }
}

- (void)drawLabel:(NSString *)text at:(NSPoint)p {
    NSFont *font = [NSFont systemFontOfSize:13.0 weight:NSFontWeightSemibold];
    NSDictionary *attrs = @{ NSFontAttributeName: font, NSForegroundColorAttributeName: [NSColor whiteColor] };
    NSSize sz = [text sizeWithAttributes:attrs];
    NSRect bg = NSMakeRect(p.x - 6.0, p.y - 4.0, sz.width + 12.0, sz.height + 8.0);
    [[NSColor colorWithCalibratedRed:0.05 green:0.07 blue:0.10 alpha:0.82] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:bg xRadius:6.0 yRadius:6.0] fill];
    [text drawAtPoint:NSMakePoint(p.x, p.y) withAttributes:attrs];
}

- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    NSRect bounds = self.bounds;
    NSRect vr = NSZeroRect;
    if (_hasSelection && _selW > 0.0 && _selH > 0.0) {
        vr = NSMakeRect(_selX / _scaleX, _selY / _scaleY, _selW / _scaleX, _selH / _scaleY);
        vr = NSIntersectionRect(vr, bounds);
    }
    [[NSColor colorWithCalibratedWhite:0.0 alpha:0.42] setFill];
    if (NSIsEmptyRect(vr)) {
        NSRectFill(bounds);
    } else {
        NSRectFill(NSMakeRect(bounds.origin.x, bounds.origin.y, bounds.size.width, vr.origin.y - bounds.origin.y));
        NSRectFill(NSMakeRect(bounds.origin.x, NSMaxY(vr), bounds.size.width, NSMaxY(bounds) - NSMaxY(vr)));
        NSRectFill(NSMakeRect(bounds.origin.x, vr.origin.y, vr.origin.x - bounds.origin.x, vr.size.height));
        NSRectFill(NSMakeRect(NSMaxX(vr), vr.origin.y, NSMaxX(bounds) - NSMaxX(vr), vr.size.height));
    }
    if (!NSIsEmptyRect(vr)) {
        [[NSColor colorWithCalibratedRed:0.25 green:0.85 blue:1.0 alpha:1.0] setStroke];
        NSBezierPath *border = [NSBezierPath bezierPathWithRect:NSInsetRect(vr, 1.0, 1.0)];
        border.lineWidth = 2.0;
        [border stroke];
        [[NSColor whiteColor] setFill];
        double hs = 5.0;
        NSRectFill(NSMakeRect(vr.origin.x - hs, vr.origin.y - hs, hs * 2.0, hs * 2.0));
        NSRectFill(NSMakeRect(NSMaxX(vr) - hs, vr.origin.y - hs, hs * 2.0, hs * 2.0));
        NSRectFill(NSMakeRect(vr.origin.x - hs, NSMaxY(vr) - hs, hs * 2.0, hs * 2.0));
        NSRectFill(NSMakeRect(NSMaxX(vr) - hs, NSMaxY(vr) - hs, hs * 2.0, hs * 2.0));
        NSString *sizeText = [NSString stringWithFormat:@"%.0f × %.0f px", _selW, _selH];
        double lx = vr.origin.x + 10.0;
        double ly = vr.origin.y + 10.0;
        if (ly + 24.0 > bounds.size.height) ly = vr.origin.y - 28.0;
        if (ly < 8.0) ly = 8.0;
        if (lx + 130.0 > bounds.size.width) lx = bounds.size.width - 140.0;
        if (lx < 8.0) lx = 8.0;
        [self drawLabel:sizeText at:NSMakePoint(lx, ly)];
    }
    NSString *hint = _mode == 1
        ? @"クリックでウインドウを撮影  ·  Space: 範囲選択に戻る  ·  Esc: キャンセル"
        : @"ドラッグして離すと撮影  ·  Space: ウィンドウを選択  ·  Esc: キャンセル  ·  Shift: 正方形  ·  矢印: 移動  ·  ⌘矢印: リサイズ  ·  ⌘A: 全画面撮影";
    NSFont *hf = [NSFont systemFontOfSize:14.0 weight:NSFontWeightMedium];
    NSDictionary *hattrs = @{ NSFontAttributeName: hf, NSForegroundColorAttributeName: [NSColor whiteColor] };
    NSSize hsz = [hint sizeWithAttributes:hattrs];
    NSRect hbg = NSMakeRect((bounds.size.width - hsz.width) * 0.5 - 12.0, 46.0, hsz.width + 24.0, hsz.height + 12.0);
    [[NSColor colorWithCalibratedRed:0.05 green:0.07 blue:0.10 alpha:0.82] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:hbg xRadius:8.0 yRadius:8.0] fill];
    [hint drawAtPoint:NSMakePoint(hbg.origin.x + 12.0, hbg.origin.y + 6.0) withAttributes:hattrs];
}
@end

static void scream_wait_until_offscreen(CGWindowID number) {
    for (int i = 0; i < 100; i++) {
        const void *ids[1] = { (const void *)(uintptr_t)number };
        CFArrayRef wanted = CFArrayCreate(NULL, ids, 1, NULL);
        CFArrayRef info = CGWindowListCreateDescriptionFromArray(wanted);
        BOOL shown = NO;
        for (NSDictionary *d in (__bridge NSArray *)info) {
            if ([d[(id)kCGWindowIsOnscreen] boolValue]) shown = YES;
        }
        if (info != NULL) CFRelease(info);
        CFRelease(wanted);
        if (!shown) break;
        usleep(2000);
    }
    usleep(20000);
}

static void scream_put_f64(uint8_t *out, size_t at, double v) {
    memcpy(out + at, &v, sizeof(v));
}

int32_t scream_pick_region(int32_t mode, uint8_t *out, size_t out_len) {
    @autoreleasepool {
        if (out == NULL || out_len < 64u || (mode != 0 && mode != 1)) return -1;
        if (g_picker_active) return 1;
        if (!CGPreflightScreenCaptureAccess()) return 3;
        CGDirectDisplayID did = scream_ui_cursor_display();
        NSScreen *screen = scream_screen_for_display(did);
        if (screen == nil) return -2;
        CGRect db = CGDisplayBounds(did);
        uint64_t packed = scream_display_pixels(did);
        uint32_t w = (uint32_t)(packed >> 32);
        uint32_t h = (uint32_t)packed;
        if (w == 0u || h == 0u || !(db.size.width > 0.0) || !(db.size.height > 0.0)) return -2;
        NSRect sframe = screen.frame;
        ScreamPickerView *view = [[ScreamPickerView alloc] initWithFrame:NSMakeRect(0.0, 0.0, sframe.size.width, sframe.size.height)];
        view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        view.imgW = (double)w;
        view.imgH = (double)h;
        view.dispX = db.origin.x;
        view.dispY = db.origin.y;
        view.dispW = db.size.width;
        view.dispH = db.size.height;
        view.scaleX = (double)w / db.size.width;
        view.scaleY = (double)h / db.size.height;
        view.mode = mode;
        view.hasSelection = NO;
        view.confirmed = NO;
        view.cancelled = NO;
        ScreamPickerPanel *win = [[ScreamPickerPanel alloc] initWithContentRect:sframe
                                                  styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
        [win setFrame:sframe display:NO];
        win.opaque = NO;
        win.backgroundColor = [NSColor clearColor];
        win.hasShadow = NO;
        win.level = NSScreenSaverWindowLevel;
        win.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary |
                                 NSWindowCollectionBehaviorStationary | NSWindowCollectionBehaviorIgnoresCycle;
        win.releasedWhenClosed = NO;
        win.hidesOnDeactivate = NO;
        win.canHide = NO;
        win.animationBehavior = NSWindowAnimationBehaviorNone;
        win.ignoresMouseEvents = NO;
        win.acceptsMouseMovedEvents = YES;
        win.contentView = view;
        g_picker_active = 1;
        g_test_picker_view = view;
        scream_allow_background_cursor(YES);
        [win makeKeyAndOrderFront:nil];
        [win orderFrontRegardless];
        [win makeFirstResponder:view];
        [[view pickerCursor] set];
        [view refreshWindowHover];
        void (^refocus)(NSNotification *) = ^(NSNotification *note) {
            (void)note;
            if (!g_picker_active || g_test_picker_view != view) return;
            [win orderFrontRegardless];
            [win makeKeyWindow];
            [[view pickerCursor] set];
        };
        NSNotificationCenter *center = [[NSWorkspace sharedWorkspace] notificationCenter];
        id spaceObserver = [center addObserverForName:NSWorkspaceActiveSpaceDidChangeNotification object:nil queue:nil usingBlock:refocus];
        id keyObserver = [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowDidResignKeyNotification object:win queue:nil usingBlock:^(NSNotification *note) {
            (void)note;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ refocus(nil); });
        }];
        id appObserver = [center addObserverForName:NSWorkspaceDidActivateApplicationNotification object:nil queue:nil usingBlock:refocus];
        fprintf(stderr, "screamshot[gui]: picker open=1 mode=%d key=%d active=%d\n", mode, win.isKeyWindow ? 1 : 0, [NSApp isActive] ? 1 : 0);
        [NSApp runModalForWindow:win];
        [center removeObserver:spaceObserver];
        [center removeObserver:appObserver];
        [[NSNotificationCenter defaultCenter] removeObserver:keyObserver];
        g_picker_active = 0;
        g_test_picker_view = nil;
        [[NSCursor arrowCursor] set];
        scream_allow_background_cursor(NO);
        CGWindowID number = (CGWindowID)win.windowNumber;
        [win orderOut:nil];
        [CATransaction flush];
        int32_t rc = 1;
        if (view.confirmed && view.hasSelection) {
            uint32_t x = (uint32_t)llround(view.selX);
            uint32_t y = (uint32_t)llround(view.selY);
            uint32_t sw = (uint32_t)llround(view.selW);
            uint32_t sh = (uint32_t)llround(view.selH);
            if (x < w && sw > w - x) sw = w - x;
            if (y < h && sh > h - y) sh = h - y;
            if (sw > 0u && sh > 0u) {
                int32_t picked_mode = view.mode;
                uint32_t picked_window = view.selWindowID;
                memcpy(out, &x, 4u);
                memcpy(out + 4u, &y, 4u);
                memcpy(out + 8u, &sw, 4u);
                memcpy(out + 12u, &sh, 4u);
                memcpy(out + 16u, &picked_mode, 4u);
                memcpy(out + 20u, &picked_window, 4u);
                memcpy(out + 24u, &w, 4u);
                memcpy(out + 28u, &h, 4u);
                scream_put_f64(out, 32u, db.origin.x + (double)x / view.scaleX);
                scream_put_f64(out, 40u, db.origin.y + (double)y / view.scaleY);
                scream_put_f64(out, 48u, (double)sw / view.scaleX);
                scream_put_f64(out, 56u, (double)sh / view.scaleY);
                rc = 0;
            }
        }
        if (rc == 0) scream_wait_until_offscreen(number);
        [win close];
        return rc;
    }
}

static void scream_test_pick_rect(double x, double y, double w, double h) {
    @autoreleasepool {
        [g_test_picker_view testPickRect:NSMakeRect(x, y, w, h)];
    }
}

static void scream_test_pick_own(void) {
    @autoreleasepool {
        ScreamPickerView *view = g_test_picker_view;
        if (view == nil) return;
        uint32_t pickerNum = view.window != nil ? (uint32_t)view.window.windowNumber : 0u;
        CFArrayRef list = CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID);
        if (list == NULL) return;
        pid_t selfPid = getpid();
        double best = 0.0;
        double cx = 0.0;
        double cy = 0.0;
        BOOL found = NO;
        for (NSDictionary *info in (__bridge NSArray *)list) {
            if ([info[(id)kCGWindowLayer] intValue] != 0) continue;
            if ([info[(id)kCGWindowOwnerPID] intValue] != selfPid) continue;
            uint32_t wid = (uint32_t)[info[(id)kCGWindowNumber] unsignedIntValue];
            if (wid == pickerNum) continue;
            NSDictionary *b = info[(id)kCGWindowBounds];
            double w = [b[@"Width"] doubleValue];
            double h = [b[@"Height"] doubleValue];
            if (w < 20.0 || h < 20.0) continue;
            double area = w * h;
            if (area > best) {
                best = area;
                cx = [b[@"X"] doubleValue] + w * 0.5;
                cy = [b[@"Y"] doubleValue] + h * 0.5;
                found = YES;
            }
        }
        CFRelease(list);
        fprintf(stderr, "screamshot[gui]: test_pick_own found=%d x=%.0f y=%.0f\n", found ? 1 : 0, cx, cy);
        if (found) [view testPickAtX:cx y:cy];
    }
}


static uint32_t scream_panel_byte(CGFloat v) {
    CGFloat scaled = v * 255.0 + 0.5;
    if (scaled < 0.0) return 0u;
    if (scaled > 255.0) return 255u;
    return (uint32_t)scaled;
}

@interface ScreamColorPanelTarget : NSObject
- (void)colorChanged:(id)sender;
@end
@implementation ScreamColorPanelTarget
- (void)colorChanged:(id)sender {
    @autoreleasepool {
        NSColor *raw = [sender color];
        if (raw == nil) return;
        NSColor *c = [raw colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
        if (c == nil) return;
        CGFloat r = 0.0, g = 0.0, b = 0.0, a = 1.0;
        [c getRed:&r green:&g blue:&b alpha:&a];
        uint32_t rr = scream_panel_byte(r);
        uint32_t gg = scream_panel_byte(g);
        uint32_t bb = scream_panel_byte(b);
        g_picked_color = (rr << 24u) | (gg << 16u) | (bb << 8u) | 0xffu;
        scream_post_action(SCREAM_ACTION_COLOR_PICKED);
    }
}
@end

int32_t scream_color_panel_open(uint32_t rgba) {
    @autoreleasepool {
        CGFloat r = (CGFloat)((rgba >> 24u) & 0xffu) / 255.0;
        CGFloat g = (CGFloat)((rgba >> 16u) & 0xffu) / 255.0;
        CGFloat b = (CGFloat)((rgba >> 8u) & 0xffu) / 255.0;
        if (g_color_panel == nil) {
            g_color_panel = [NSColorPanel sharedColorPanel];
            if (g_color_panel == nil) return 1;
            g_color_panel_target = [[ScreamColorPanelTarget alloc] init];
            [g_color_panel setShowsAlpha:NO];
            [g_color_panel setContinuous:NO];
        }
        g_picked_color = 0u;
        [g_color_panel setTarget:nil];
        [g_color_panel setAction:NULL];
        [g_color_panel setColor:[NSColor colorWithSRGBRed:r green:g blue:b alpha:1.0]];
        [g_color_panel setTarget:g_color_panel_target];
        [g_color_panel setAction:@selector(colorChanged:)];
        [NSApp activateIgnoringOtherApps:YES];
        [g_color_panel makeKeyAndOrderFront:nil];
        return 0;
    }
}

uint64_t scream_take_picked_color(void) {
    @autoreleasepool {
        uint64_t out = (uint64_t)g_picked_color;
        g_picked_color = 0u;
        return out;
    }
}


