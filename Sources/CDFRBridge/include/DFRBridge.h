#ifndef DFRBridge_h
#define DFRBridge_h

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

void TBSetSystemModalShowsCloseBox(BOOL showsCloseBox);
void TBSetControlStripPresence(NSTouchBarItemIdentifier identifier, BOOL present);
void TBAddSystemTrayItem(NSTouchBarItem *item);
void TBRemoveSystemTrayItem(NSTouchBarItem *item);
BOOL TBPresentSystemModalTouchBar(NSTouchBar *touchBar, long long placement, NSTouchBarItemIdentifier _Nullable trayIdentifier);
void TBDismissSystemModalTouchBar(NSTouchBar *touchBar);
void TBMinimizeSystemModalTouchBar(NSTouchBar *touchBar);

BOOL TBGetBuiltInBrightness(float *outBrightness);
BOOL TBSetBuiltInBrightness(float brightness);

BOOL TBLockScreenImmediate(void);

BOOL TBMediaSendCommand(int command);
void TBMediaFetchNowPlaying(void (^completion)(NSString * _Nullable title, NSString * _Nullable artist, BOOL isPlaying));

NS_ASSUME_NONNULL_END

#endif /* DFRBridge_h */
