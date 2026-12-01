@import AppKit;
@import ApplicationServices;
@import ServiceManagement;

#define DEFAULT_LINES 3
#define SIGN(x) (((x) > 0) - ((x) < 0))

static NSString *const AX_NOTIFICATION = @"com.apple.accessibility.api";
static NSString *const ACCESSIBILITY_SETTINGS_URL =
    @"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility";
static NSString *const LINES_KEY = @"lines";
static NSString *const ENABLED_KEY = @"enabled";

static int LINES;
static bool ENABLED;
static CFMachPortRef TAP;
static CFRunLoopSourceRef SOURCE;

static CGEventRef tapCallback(CGEventTapProxy proxy,
                              CGEventType type, CGEventRef event, void *userInfo)
{
    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        if (TAP && ENABLED)
            CGEventTapEnable(TAP, true);
        return event;
    }

    if (CGEventGetIntegerValueField(event, kCGScrollWheelEventIsContinuous) == 0) {
        int delta = (int)CGEventGetIntegerValueField(event, kCGScrollWheelEventPointDeltaAxis1);
        CGEventSetIntegerValueField(event, kCGScrollWheelEventDeltaAxis1, SIGN(delta) * LINES);
    }

    return event;
}

static bool getIntPreference(CFStringRef key, int *valuePtr)
{
    CFNumberRef number = (CFNumberRef)CFPreferencesCopyAppValue(
        key, kCFPreferencesCurrentApplication
    );
    bool got = false;
    if (number != NULL) {
        if (CFGetTypeID(number) == CFNumberGetTypeID())
            got = CFNumberGetValue(number, kCFNumberIntType, valuePtr);
        CFRelease(number);
    }

    return got;
}

static bool startTap(void)
{
    if (TAP)
        return true;

    TAP = CGEventTapCreate(
        kCGSessionEventTap, kCGHeadInsertEventTap, kCGEventTapOptionDefault,
        CGEventMaskBit(kCGEventScrollWheel), tapCallback, NULL
    );
    if (!TAP)
        return false;

    SOURCE = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, TAP, 0);
    if (!SOURCE) {
        CFMachPortInvalidate(TAP);
        CFRelease(TAP);
        TAP = NULL;
        return false;
    }

    CFRunLoopAddSource(CFRunLoopGetMain(), SOURCE, kCFRunLoopCommonModes);
    CGEventTapEnable(TAP, ENABLED);
    return true;
}

static void stopTap(void)
{
    if (SOURCE) {
        CFRunLoopRemoveSource(CFRunLoopGetMain(), SOURCE, kCFRunLoopCommonModes);
        CFRelease(SOURCE);
        SOURCE = NULL;
    }
    if (TAP) {
        CGEventTapEnable(TAP, false);
        CFMachPortInvalidate(TAP);
        CFRelease(TAP);
        TAP = NULL;
    }
}

@interface AppDelegate : NSObject <NSApplicationDelegate, NSMenuDelegate>
@property (strong) NSStatusItem *statusItem;
@property (assign) BOOL trusted;
@property (assign) BOOL tapFailed;
@end

@implementation AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    if (!getIntPreference((__bridge CFStringRef)LINES_KEY, &LINES))
        LINES = DEFAULT_LINES;
    id enabled = [NSUserDefaults.standardUserDefaults objectForKey:ENABLED_KEY];
    ENABLED = [enabled isKindOfClass:NSNumber.class] ? [enabled boolValue] : true;

    self.statusItem = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    NSImage *image = [NSImage imageWithSystemSymbolName:@"computermouse"
                               accessibilityDescription:@"DiscreteScroll"];
    image.template = YES;
    self.statusItem.button.image = image;
    self.statusItem.button.toolTip = @"DiscreteScroll";
    NSMenu *menu = [NSMenu new];
    menu.delegate = self;
    self.statusItem.menu = menu;

    // Keep observing for the whole lifetime, so that a revoked permission
    // tears down the tap immediately instead of leaving the mouse stuck.
    [NSDistributedNotificationCenter.defaultCenter
        addObserverForName:AX_NOTIFICATION object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(NSNotification *note) {
                    // The notification can arrive before the change takes effect.
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)),
                                   dispatch_get_main_queue(), ^{ [self refreshAccess]; });
                }];
    // Fallback in case a notification is missed.
    NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES block:^(NSTimer *t) {
        [self refreshAccess];
    }];
    timer.tolerance = 1.0;

    NSDictionary *options = @{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES};
    AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options);
    [self refreshAccess];
}

- (void)refreshAccess
{
    self.trusted = AXIsProcessTrusted();
    if (self.trusted && !TAP) {
        self.tapFailed = !startTap();
    } else if (!self.trusted && TAP) {
        stopTap();
    }
    self.statusItem.button.appearsDisabled = !(TAP && ENABLED);
}

#pragma mark - Menu

- (NSMenuItem *)addItemTo:(NSMenu *)menu title:(NSString *)title action:(SEL)action
{
    NSMenuItem *item = [menu addItemWithTitle:title action:action keyEquivalent:@""];
    item.target = self;
    return item;
}

- (void)menuNeedsUpdate:(NSMenu *)menu
{
    [self refreshAccess];
    [menu removeAllItems];

    [self addItemTo:menu title:@"Enabled" action:@selector(toggleEnabled:)].state =
        ENABLED ? NSControlStateValueOn : NSControlStateValueOff;

    NSMenuItem *linesItem = [menu addItemWithTitle:@"Lines per Notch" action:nil keyEquivalent:@""];
    NSMenu *linesMenu = [NSMenu new];
    int magnitude = abs(LINES);
    for (int n = 1; n <= 10; n++) {
        NSMenuItem *item = [self addItemTo:linesMenu
                                     title:[NSString stringWithFormat:@"%d", n]
                                    action:@selector(selectLines:)];
        item.tag = n;
        item.state = n == magnitude ? NSControlStateValueOn : NSControlStateValueOff;
    }
    if (magnitude < 1 || magnitude > 10) {
        [linesMenu addItem:NSMenuItem.separatorItem];
        NSMenuItem *custom = [linesMenu addItemWithTitle:
                                  [NSString stringWithFormat:@"Custom (%d)", magnitude]
                                                  action:nil keyEquivalent:@""];
        custom.state = NSControlStateValueOn;
    }
    linesItem.submenu = linesMenu;

    [self addItemTo:menu title:@"Invert Direction" action:@selector(toggleInvert:)].state =
        LINES < 0 ? NSControlStateValueOn : NSControlStateValueOff;

    if (!self.trusted) {
        [menu addItem:NSMenuItem.separatorItem];
        [menu addItemWithTitle:@"⚠ Accessibility access required" action:nil keyEquivalent:@""];
        [self addItemTo:menu title:@"Open Accessibility Settings…"
                 action:@selector(openAccessibilitySettings:)];
    } else if (self.tapFailed) {
        [menu addItem:NSMenuItem.separatorItem];
        [menu addItemWithTitle:@"⚠ Could not create event tap" action:nil keyEquivalent:@""];
    }

    [menu addItem:NSMenuItem.separatorItem];
    if (@available(macOS 13.0, *)) {
        SMAppServiceStatus status = SMAppService.mainAppService.status;
        NSMenuItem *login = [self addItemTo:menu title:@"Launch at Login"
                                     action:@selector(toggleLaunchAtLogin:)];
        login.state = status == SMAppServiceStatusEnabled ? NSControlStateValueOn
                    : status == SMAppServiceStatusRequiresApproval ? NSControlStateValueMixed
                    : NSControlStateValueOff;
    }
    NSMenuItem *quit = [menu addItemWithTitle:@"Quit DiscreteScroll"
                                       action:@selector(terminate:) keyEquivalent:@"q"];
    quit.target = NSApp;
}

#pragma mark - Actions

- (void)toggleEnabled:(id)sender
{
    ENABLED = !ENABLED;
    [NSUserDefaults.standardUserDefaults setBool:ENABLED forKey:ENABLED_KEY];
    if (TAP)
        CGEventTapEnable(TAP, ENABLED);
    [self refreshAccess];
}

- (void)saveLines
{
    [NSUserDefaults.standardUserDefaults setInteger:LINES forKey:LINES_KEY];
}

- (void)selectLines:(NSMenuItem *)sender
{
    LINES = LINES < 0 ? -(int)sender.tag : (int)sender.tag;
    [self saveLines];
}

- (void)toggleInvert:(id)sender
{
    LINES = -LINES;
    [self saveLines];
}

- (void)openAccessibilitySettings:(id)sender
{
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:ACCESSIBILITY_SETTINGS_URL]];
}

- (void)toggleLaunchAtLogin:(id)sender
{
    if (@available(macOS 13.0, *)) {
        SMAppService *service = SMAppService.mainAppService;
        NSError *error = nil;
        if (service.status == SMAppServiceStatusEnabled) {
            [service unregisterAndReturnError:&error];
        } else if (service.status == SMAppServiceStatusRequiresApproval) {
            [SMAppService openSystemSettingsLoginItems];
        } else {
            [service registerAndReturnError:&error];
            if (service.status == SMAppServiceStatusRequiresApproval)
                [SMAppService openSystemSettingsLoginItems];
        }
        if (error) {
            NSAlert *alert = [NSAlert alertWithError:error];
            alert.messageText = @"Could not change the login item.";
            if (@available(macOS 14.0, *))
                [NSApp activate];
            else
                [NSApp activateIgnoringOtherApps:YES];
            [alert runModal];
        }
    }
}

@end

int main(void)
{
    @autoreleasepool {
        static AppDelegate *delegate;
        delegate = [AppDelegate new];
        NSApplication.sharedApplication.delegate = delegate;
        [NSApp run];
    }

    return EXIT_SUCCESS;
}
