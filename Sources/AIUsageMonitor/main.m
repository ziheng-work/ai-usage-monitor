#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>
#import "UsageCollector.h"

static NSString * const kPrefOriginX     = @"HUDOriginX";
static NSString * const kPrefOriginY     = @"HUDOriginY";
static NSString * const kPrefPinned      = @"DesktopWidgetPinnedOnTop";
static NSString * const kPrefCompact     = @"HUDCompactMode";
static NSString * const kSingleInstNotif = @"com.ziheng.ai-usage-monitor.activate";
static NSString * const kLaunchAgentId   = @"com.ziheng.ai-usage-monitor";

static const CGFloat kHUDWidth          = 338.0;
static const CGFloat kHUDHeightFull     = 324.0;
static const CGFloat kHUDHeightCompact  = 118.0;

@interface FloatingPanel : NSPanel
@end

@implementation FloatingPanel
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return NO; }
@end

@interface DraggableWebView : WKWebView
@end

@implementation DraggableWebView
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    return YES;
}
- (void)mouseDown:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    // Reserve top-right corner for the 4 action buttons; everywhere else drags the widget natively
    BOOL inActionButtons = (p.x >= self.bounds.size.width - 126.0 && p.y >= self.bounds.size.height - 46.0);
    if (inActionButtons) {
        [super mouseDown:event];
    } else {
        [self.window performWindowDragWithEvent:event];
    }
}
@end

@interface AppDelegate : NSObject <NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate, NSWindowDelegate>
@property (nonatomic, strong) FloatingPanel *panel;
@property (nonatomic, strong) DraggableWebView *webView;
@property (nonatomic, strong) NSStatusItem *statusItem;
@property (nonatomic, strong) NSTimer *pollTimer;
@property (nonatomic, strong) NSMenuItem *toggleVisItem;
@property (nonatomic, strong) NSMenuItem *pinItem;
@property (nonatomic, strong) NSMenuItem *compactItem;
@property (nonatomic, strong) NSMenuItem *loginItem;
@property (nonatomic, assign) BOOL pinnedOnTop;
@property (nonatomic, assign) BOOL compactMode;
@property (nonatomic, assign) BOOL webReady;
@property (nonatomic, assign) BOOL isRefreshing;
@property (nonatomic, assign) NSInteger externalProviderCount;
@property (nonatomic, strong) dispatch_queue_t collectorQueue;
@property (nonatomic, strong) UsageSnapshot *latestSnapshot;
@end

@implementation AppDelegate

- (NSString *)launchAgentPath {
    return [NSHomeDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"Library/LaunchAgents/%@.plist", kLaunchAgentId]];
}

- (BOOL)isLaunchAtLoginEnabled {
    return [[NSFileManager defaultManager] fileExistsAtPath:[self launchAgentPath]];
}

- (void)toggleLaunchAtLogin:(id)sender {
    NSString *plistPath = [self launchAgentPath];
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([self isLaunchAtLoginEnabled]) {
        [fm removeItemAtPath:plistPath error:nil];
    } else {
        NSString *dir = [plistPath stringByDeletingLastPathComponent];
        [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *execPath = [[NSBundle mainBundle] executablePath];
        if (execPath.length > 0) {
            NSDictionary *plist = @{
                @"Label": kLaunchAgentId,
                @"ProgramArguments": @[execPath],
                @"RunAtLoad": @YES,
                @"KeepAlive": @NO
            };
            [plist writeToFile:plistPath atomically:YES];
        }
    }
    [self syncMenuStates];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    self.collectorQueue = dispatch_queue_create("com.ziheng.ai-usage-monitor.collector", DISPATCH_QUEUE_SERIAL);
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    // Default: desktop wallpaper layer (widget mode, NOT floating over windows)
    self.pinnedOnTop = [ud boolForKey:kPrefPinned];
    self.compactMode = [ud boolForKey:kPrefCompact];

    [self setupStatusItem];
    [self setupFloatingHUD];

    // Listen for second-launch activation requests
    [[NSDistributedNotificationCenter defaultCenter] addObserver:self
                                                        selector:@selector(handleActivateNotification:)
                                                            name:kSingleInstNotif
                                                          object:nil];

    [self refreshUsageNow:nil];
    self.pollTimer = [NSTimer scheduledTimerWithTimeInterval:3.0
                                                      target:self
                                                    selector:@selector(refreshUsageNow:)
                                                    userInfo:nil
                                                     repeats:YES];
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    [self.pollTimer invalidate];
    self.pollTimer = nil;
    [[NSDistributedNotificationCenter defaultCenter] removeObserver:self];
    [self.webView.configuration.userContentController removeScriptMessageHandlerForName:@"hud"];
}

- (void)handleActivateNotification:(NSNotification *)note {
    [self showHUD];
}

- (void)setupStatusItem {
    self.statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
    if (self.statusItem.button) {
        self.statusItem.button.title = @"AG -- · CX --";
        self.statusItem.button.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightMedium];
    }

    NSMenu *menu = [[NSMenu alloc] init];

    self.toggleVisItem = [[NSMenuItem alloc] initWithTitle:@"隐藏桌面小组件" action:@selector(toggleHUDVisibility:) keyEquivalent:@"h"];
    self.toggleVisItem.target = self;
    [menu addItem:self.toggleVisItem];

    self.pinItem = [[NSMenuItem alloc] initWithTitle:@"临时置顶悬浮（默认贴合桌面）" action:@selector(togglePinMode:) keyEquivalent:@"p"];
    self.pinItem.target = self;
    [menu addItem:self.pinItem];

    self.compactItem = [[NSMenuItem alloc] initWithTitle:@"紧凑尺寸（中号小组件）" action:@selector(toggleCompactMode:) keyEquivalent:@"m"];
    self.compactItem.target = self;
    [menu addItem:self.compactItem];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *refreshItem = [[NSMenuItem alloc] initWithTitle:@"立即刷新" action:@selector(refreshUsageNow:) keyEquivalent:@"r"];
    refreshItem.target = self;
    [menu addItem:refreshItem];

    NSMenuItem *resetPosItem = [[NSMenuItem alloc] initWithTitle:@"重置小组件位置到桌面右上角" action:@selector(resetHUDPosition:) keyEquivalent:@""];
    resetPosItem.target = self;
    [menu addItem:resetPosItem];

    NSMenuItem *openProvidersItem = [[NSMenuItem alloc] initWithTitle:@"打开第三方 Agent 插件目录…" action:@selector(openProvidersFolder:) keyEquivalent:@""];
    openProvidersItem.target = self;
    [menu addItem:openProvidersItem];

    [menu addItem:[NSMenuItem separatorItem]];

    self.loginItem = [[NSMenuItem alloc] initWithTitle:@"开机自动启动" action:@selector(toggleLaunchAtLogin:) keyEquivalent:@""];
    self.loginItem.target = self;
    [menu addItem:self.loginItem];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *quitItem = [[NSMenuItem alloc] initWithTitle:@"退出 AI 用量监控" action:@selector(terminate:) keyEquivalent:@"q"];
    [menu addItem:quitItem];

    self.statusItem.menu = menu;
    [self syncMenuStates];
}

- (NSRect)defaultHUDFrameForHeight:(CGFloat)h {
    NSScreen *screen = [NSScreen mainScreen];
    NSRect vf = screen ? screen.visibleFrame : NSMakeRect(0, 0, 1440, 900);
    CGFloat x = NSMaxX(vf) - kHUDWidth - 18.0;
    CGFloat y = NSMaxY(vf) - h - 18.0;
    return NSMakeRect(x, y, kHUDWidth, h);
}

- (void)setupFloatingHUD {
    CGFloat h = self.compactMode ? kHUDHeightCompact : kHUDHeightFull;
    NSRect frame = [self defaultHUDFrameForHeight:h];

    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud objectForKey:kPrefOriginX] != nil && [ud objectForKey:kPrefOriginY] != nil) {
        CGFloat savedX = [ud doubleForKey:kPrefOriginX];
        CGFloat savedY = [ud doubleForKey:kPrefOriginY];
        NSPoint probe = NSMakePoint(savedX + 40, savedY + 40);
        for (NSScreen *scr in [NSScreen screens]) {
            if (NSPointInRect(probe, scr.visibleFrame)) {
                frame.origin = NSMakePoint(savedX, savedY);
                frame = [self clampedFrame:frame onScreen:scr];
                break;
            }
        }
    }

    NSWindowStyleMask mask = NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel;
    self.panel = [[FloatingPanel alloc] initWithContentRect:frame
                                                  styleMask:mask
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    self.panel.delegate = self;
    self.panel.opaque = NO;
    self.panel.backgroundColor = [NSColor clearColor];
    self.panel.hasShadow = YES;
    self.panel.hidesOnDeactivate = NO;
    self.panel.releasedWhenClosed = NO;
    self.panel.appearance = [NSAppearance appearanceNamed:NSAppearanceNameVibrantDark];

    [self applyWindowLevel];

    // Native macOS vibrancy glass backdrop
    NSVisualEffectView *vfx = [[NSVisualEffectView alloc] initWithFrame:NSMakeRect(0, 0, frame.size.width, frame.size.height)];
    vfx.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    vfx.material = NSVisualEffectMaterialHUDWindow;
    vfx.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    vfx.state = NSVisualEffectStateActive;
    vfx.wantsLayer = YES;
    vfx.layer.cornerRadius = 22.0;
    vfx.layer.masksToBounds = YES;

    WKWebViewConfiguration *cfg = [[WKWebViewConfiguration alloc] init];
    [cfg.userContentController addScriptMessageHandler:self name:@"hud"];

    self.webView = [[DraggableWebView alloc] initWithFrame:vfx.bounds configuration:cfg];
    self.webView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.webView.navigationDelegate = self;
    [self.webView setValue:@NO forKey:@"drawsBackground"];

    [vfx addSubview:self.webView];
    self.panel.contentView = vfx;

    NSString *htmlPath = [[NSBundle mainBundle] pathForResource:@"hud" ofType:@"html"];
    if (htmlPath) {
        NSURL *fileURL = [NSURL fileURLWithPath:htmlPath];
        [self.webView loadFileURL:fileURL allowingReadAccessToURL:[fileURL URLByDeletingLastPathComponent]];
    }

    [self.panel orderFrontRegardless];
    [self syncMenuStates];
}

- (void)applyWindowLevel {
    if (self.pinnedOnTop) {
        self.panel.level = NSFloatingWindowLevel;
        self.panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;
    } else {
        // Sits above Finder's desktop icon layer (so clicks & drags work!) yet strictly below all normal app windows
        self.panel.level = (NSWindowLevel)(CGWindowLevelForKey(kCGDesktopIconWindowLevelKey) + 1);
        self.panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorStationary | NSWindowCollectionBehaviorIgnoresCycle;
    }
}

- (void)syncMenuStates {
    self.toggleVisItem.title = self.panel.isVisible ? @"隐藏桌面小组件" : @"显示桌面小组件";
    self.pinItem.state = self.pinnedOnTop ? NSControlStateValueOn : NSControlStateValueOff;
    self.compactItem.state = self.compactMode ? NSControlStateValueOn : NSControlStateValueOff;
    self.loginItem.state = [self isLaunchAtLoginEnabled] ? NSControlStateValueOn : NSControlStateValueOff;
    [self pushUiStateToWeb];
}

- (void)pushUiStateToWeb {
    if (!self.webReady) return;
    NSString *js = [NSString stringWithFormat:@"window.updateUiState({pinned:%@, compact:%@});",
                    self.pinnedOnTop ? @"true" : @"false",
                    self.compactMode ? @"true" : @"false"];
    [self.webView evaluateJavaScript:js completionHandler:nil];
}

- (void)pushSnapshotToWeb {
    if (!self.webReady || !self.latestSnapshot) return;
    NSData *jsonData = [NSJSONSerialization dataWithJSONObject:self.latestSnapshot.payload options:0 error:nil];
    if (!jsonData) return;
    NSString *jsonStr = [[NSString alloc] initWithData:jsonData encoding:NSUTF8StringEncoding];
    NSString *js = [NSString stringWithFormat:@"window.updateUsageData(%@);", jsonStr];
    [self.webView evaluateJavaScript:js completionHandler:nil];
}

- (NSRect)clampedFrame:(NSRect)frame onScreen:(NSScreen *)screen {
    if (!screen) return frame;
    NSRect vf = screen.visibleFrame;
    if (frame.origin.x < NSMinX(vf) + 8.0) frame.origin.x = NSMinX(vf) + 8.0;
    if (NSMaxX(frame) > NSMaxX(vf) - 8.0) frame.origin.x = NSMaxX(vf) - frame.size.width - 8.0;
    if (frame.origin.y < NSMinY(vf) + 8.0) frame.origin.y = NSMinY(vf) + 8.0;
    if (NSMaxY(frame) > NSMaxY(vf) - 8.0) frame.origin.y = NSMaxY(vf) - frame.size.height - 8.0;
    return frame;
}

- (CGFloat)desiredHUDHeight {
    if (self.compactMode) return kHUDHeightCompact;
    CGFloat extra = MIN((CGFloat)self.externalProviderCount, 3.0) * 144.0;
    return MIN(680.0, kHUDHeightFull + extra);
}

- (void)openProvidersFolder:(id)sender {
    NSString *dir = [NSHomeDirectory() stringByAppendingPathComponent:@".config/ai-usage-monitor/providers"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:dir]];
}

- (void)refreshUsageNow:(id)sender {
    if (self.isRefreshing) return;
    self.isRefreshing = YES;
    dispatch_async(self.collectorQueue, ^{
        UsageSnapshot *snap = [UsageCollector collectSnapshot];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.isRefreshing = NO;
            self.latestSnapshot = snap;
            NSArray *ext = [snap.payload[@"providers"] isKindOfClass:[NSArray class]] ? snap.payload[@"providers"] : @[];
            NSInteger newCount = (NSInteger)ext.count;
            if (newCount != self.externalProviderCount) {
                self.externalProviderCount = newCount;
                if (!self.compactMode && self.panel) {
                    NSRect cur = self.panel.frame;
                    CGFloat newH = [self desiredHUDHeight];
                    NSRect next = NSMakeRect(cur.origin.x, NSMaxY(cur) - newH, kHUDWidth, newH);
                    next = [self clampedFrame:next onScreen:(self.panel.screen ?: [NSScreen mainScreen])];
                    [self.panel setFrame:next display:YES animate:YES];
                    [self saveHUDPosition];
                }
            }
            if (self.statusItem.button) {
                self.statusItem.button.title = snap.menuBarTitle;
            }
            [self pushSnapshotToWeb];
        });
    });
}

- (void)showHUD {
    [self.panel orderFrontRegardless];
    [self syncMenuStates];
}

- (void)toggleHUDVisibility:(id)sender {
    if (self.panel.isVisible) {
        [self.panel orderOut:nil];
    } else {
        [self.panel orderFrontRegardless];
    }
    [self syncMenuStates];
}

- (void)togglePinMode:(id)sender {
    self.pinnedOnTop = !self.pinnedOnTop;
    [[NSUserDefaults standardUserDefaults] setBool:self.pinnedOnTop forKey:kPrefPinned];
    [self applyWindowLevel];
    [self.panel orderFrontRegardless];
    [self syncMenuStates];
}

- (void)toggleCompactMode:(id)sender {
    self.compactMode = !self.compactMode;
    [[NSUserDefaults standardUserDefaults] setBool:self.compactMode forKey:kPrefCompact];

    NSRect cur = self.panel.frame;
    CGFloat newH = [self desiredHUDHeight];
    // Keep top-left corner anchored while resizing height, clamped to screen visibleFrame
    CGFloat topY = NSMaxY(cur);
    NSRect next = NSMakeRect(cur.origin.x, topY - newH, kHUDWidth, newH);
    next = [self clampedFrame:next onScreen:(self.panel.screen ?: [NSScreen mainScreen])];
    [self.panel setFrame:next display:YES animate:YES];
    [self saveHUDPosition];
    [self syncMenuStates];
}

- (void)resetHUDPosition:(id)sender {
    CGFloat h = [self desiredHUDHeight];
    NSRect frame = [self defaultHUDFrameForHeight:h];
    [self.panel setFrame:frame display:YES animate:YES];
    [self saveHUDPosition];
    [self.panel orderFrontRegardless];
    [self syncMenuStates];
}

- (void)saveHUDPosition {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setDouble:self.panel.frame.origin.x forKey:kPrefOriginX];
    [ud setDouble:self.panel.frame.origin.y forKey:kPrefOriginY];
}

#pragma mark - NSWindowDelegate
- (void)windowDidMove:(NSNotification *)notification {
    [self saveHUDPosition];
}

#pragma mark - WKNavigationDelegate
- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    self.webReady = YES;
    [self pushUiStateToWeb];
    [self pushSnapshotToWeb];
}

#pragma mark - WKScriptMessageHandler
- (void)userContentController:(WKUserContentController *)userContentController
      didReceiveScriptMessage:(WKScriptMessage *)message {
    NSDictionary *body = [message.body isKindOfClass:[NSDictionary class]] ? message.body : nil;
    NSString *action = body[@"action"];
    if ([action isEqualToString:@"drag"]) {
        NSEvent *ev = [NSApp currentEvent];
        if (ev) [self.panel performWindowDragWithEvent:ev];
    } else if ([action isEqualToString:@"togglePin"]) {
        [self togglePinMode:nil];
    } else if ([action isEqualToString:@"toggleCompact"]) {
        [self toggleCompactMode:nil];
    } else if ([action isEqualToString:@"refresh"]) {
        [self refreshUsageNow:nil];
    } else if ([action isEqualToString:@"hide"]) {
        [self.panel orderOut:nil];
        [self syncMenuStates];
    }
}

@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        // Single-instance guard: if already running, bring existing HUD to front and exit
        NSString *bundleId = [[NSBundle mainBundle] bundleIdentifier];
        if (bundleId.length > 0) {
            NSArray<NSRunningApplication *> *running = [NSRunningApplication runningApplicationsWithBundleIdentifier:bundleId];
            if (running.count > 1) {
                [[NSDistributedNotificationCenter defaultCenter] postNotificationName:kSingleInstNotif
                                                                               object:nil
                                                                             userInfo:nil
                                                                   deliverImmediately:YES];
                return 0;
            }
        }

        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        AppDelegate *delegate = [[AppDelegate alloc] init];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
