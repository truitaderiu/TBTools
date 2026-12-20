#import "DFRBridge.h"
#import <CoreGraphics/CoreGraphics.h>
#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>

typedef void (*DFRShowCloseBoxFn)(BOOL);
typedef void (*DFRSetPresenceFn)(NSTouchBarItemIdentifier, BOOL);
typedef int (*DisplayGetBrightnessFn)(CGDirectDisplayID, float *);
typedef int (*DisplaySetBrightnessFn)(CGDirectDisplayID, float);
typedef int (*LockScreenFn)(void);
typedef Boolean (*MRSendCommandFn)(int, CFDictionaryRef);
typedef void (^MRNowPlayingBlock)(CFDictionaryRef);
typedef void (*MRGetNowPlayingFn)(dispatch_queue_t, MRNowPlayingBlock);

static void *TBOpenFramework(const char *path) {
    return dlopen(path, RTLD_LAZY | RTLD_LOCAL);
}

static DFRShowCloseBoxFn TBLoadShowCloseBox(void) {
    static DFRShowCloseBoxFn fn = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *handle = TBOpenFramework("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation");
        if (handle) {
            fn = (DFRShowCloseBoxFn)dlsym(handle, "DFRSystemModalShowsCloseBoxWhenFrontMost");
        }
    });
    return fn;
}

static DFRSetPresenceFn TBLoadSetPresence(void) {
    static DFRSetPresenceFn fn = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *handle = TBOpenFramework("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation");
        if (handle) {
            fn = (DFRSetPresenceFn)dlsym(handle, "DFRElementSetControlStripPresenceForIdentifier");
        }
    });
    return fn;
}

void TBSetSystemModalShowsCloseBox(BOOL showsCloseBox) {
    DFRShowCloseBoxFn fn = TBLoadShowCloseBox();
    if (fn) {
        fn(showsCloseBox);
    }
}

void TBSetControlStripPresence(NSTouchBarItemIdentifier identifier, BOOL present) {
    DFRSetPresenceFn fn = TBLoadSetPresence();
    if (fn) {
        fn(identifier, present);
    }
}

void TBAddSystemTrayItem(NSTouchBarItem *item) {
    SEL sel = NSSelectorFromString(@"addSystemTrayItem:");
    Method method = class_getClassMethod([NSTouchBarItem class], sel);
    if (!method) return;
    void (*fn)(Class, SEL, id) = (void (*)(Class, SEL, id))method_getImplementation(method);
    fn([NSTouchBarItem class], sel, item);
}

void TBRemoveSystemTrayItem(NSTouchBarItem *item) {
    SEL sel = NSSelectorFromString(@"removeSystemTrayItem:");
    Method method = class_getClassMethod([NSTouchBarItem class], sel);
    if (!method) return;
    void (*fn)(Class, SEL, id) = (void (*)(Class, SEL, id))method_getImplementation(method);
    fn([NSTouchBarItem class], sel, item);
}

BOOL TBPresentSystemModalTouchBar(NSTouchBar *touchBar, long long placement, NSTouchBarItemIdentifier trayIdentifier) {
    SEL selWithPlacement = NSSelectorFromString(@"presentSystemModalTouchBar:placement:systemTrayItemIdentifier:");
    Method methodPlacement = class_getClassMethod([NSTouchBar class], selWithPlacement);
    if (methodPlacement) {
        void (*fn)(Class, SEL, id, long long, id) = (void (*)(Class, SEL, id, long long, id))method_getImplementation(methodPlacement);
        fn([NSTouchBar class], selWithPlacement, touchBar, placement, trayIdentifier);
        return YES;
    }

    SEL selFallback = NSSelectorFromString(@"presentSystemModalTouchBar:systemTrayItemIdentifier:");
    Method methodFallback = class_getClassMethod([NSTouchBar class], selFallback);
    if (methodFallback) {
        void (*fn)(Class, SEL, id, id) = (void (*)(Class, SEL, id, id))method_getImplementation(methodFallback);
        fn([NSTouchBar class], selFallback, touchBar, trayIdentifier);
        return YES;
    }

    return NO;
}

void TBDismissSystemModalTouchBar(NSTouchBar *touchBar) {
    SEL sel = NSSelectorFromString(@"dismissSystemModalTouchBar:");
    Method method = class_getClassMethod([NSTouchBar class], sel);
    if (!method) return;
    void (*fn)(Class, SEL, id) = (void (*)(Class, SEL, id))method_getImplementation(method);
    fn([NSTouchBar class], sel, touchBar);
}

void TBMinimizeSystemModalTouchBar(NSTouchBar *touchBar) {
    SEL sel = NSSelectorFromString(@"minimizeSystemModalTouchBar:");
    Method method = class_getClassMethod([NSTouchBar class], sel);
    if (!method) return;
    void (*fn)(Class, SEL, id) = (void (*)(Class, SEL, id))method_getImplementation(method);
    fn([NSTouchBar class], sel, touchBar);
}

BOOL TBGetBuiltInBrightness(float *outBrightness) {
    static DisplayGetBrightnessFn fn = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *handle = TBOpenFramework("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices");
        if (handle) {
            fn = (DisplayGetBrightnessFn)dlsym(handle, "DisplayServicesGetBrightness");
        }
    });
    if (!fn || !outBrightness) return NO;
    float value = 0.0f;
    if (fn(CGMainDisplayID(), &value) == 0) {
        *outBrightness = value;
        return YES;
    }
    return NO;
}

BOOL TBSetBuiltInBrightness(float brightness) {
    static DisplaySetBrightnessFn fn = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *handle = TBOpenFramework("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices");
        if (handle) {
            fn = (DisplaySetBrightnessFn)dlsym(handle, "DisplayServicesSetBrightness");
        }
    });
    if (!fn) return NO;
    float clamped = brightness < 0.0f ? 0.0f : (brightness > 1.0f ? 1.0f : brightness);
    return fn(CGMainDisplayID(), clamped) == 0;
}

BOOL TBLockScreenImmediate(void) {
    static LockScreenFn fn = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *handle = TBOpenFramework("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login");
        if (handle) {
            fn = (LockScreenFn)dlsym(handle, "SACLockScreenImmediate");
        }
    });
    if (!fn) return NO;
    fn();
    return YES;
}

BOOL TBMediaSendCommand(int command) {
    static MRSendCommandFn fn = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *handle = TBOpenFramework("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote");
        if (handle) {
            fn = (MRSendCommandFn)dlsym(handle, "MRMediaRemoteSendCommand");
        }
    });
    if (!fn) return NO;
    return fn(command, NULL) ? YES : NO;
}

void TBMediaFetchNowPlaying(void (^completion)(NSString * _Nullable title, NSString * _Nullable artist, BOOL isPlaying)) {
    static MRGetNowPlayingFn fn = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *handle = TBOpenFramework("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote");
        if (handle) {
            fn = (MRGetNowPlayingFn)dlsym(handle, "MRMediaRemoteGetNowPlayingInfo");
        }
    });
    if (!fn) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(nil, nil, NO);
        });
        return;
    }

    fn(dispatch_get_main_queue(), ^(CFDictionaryRef infoRef) {
        if (!infoRef) {
            completion(nil, nil, NO);
            return;
        }
        NSDictionary *info = (__bridge NSDictionary *)infoRef;
        NSString *title = info[@"kMRMediaRemoteNowPlayingInfoTitle"];
        NSString *artist = info[@"kMRMediaRemoteNowPlayingInfoArtist"];
        NSNumber *playbackRate = info[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"];
        BOOL isPlaying = playbackRate ? ([playbackRate doubleValue] > 0.0) : NO;
        completion([title isKindOfClass:[NSString class]] ? title : nil,
                   [artist isKindOfClass:[NSString class]] ? artist : nil,
                   isPlaying);
    });
}
