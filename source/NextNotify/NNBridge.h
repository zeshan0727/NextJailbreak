// Next Notify - the only contact points between the Island and Glow engines.
// Everything here must be called on the main thread.
#pragma once
#import <UIKit/UIKit.h>

#define NN_VERSION "1.1.0"
#ifdef NN_ROOTLESS
#define NN_SCHEME "Rootless"
#else
#define NN_SCHEME "RootHide"
#endif

#ifdef __cplusplus
extern "C" {
#endif

// Implemented by License.m. NO until this iPhone is activated.
BOOL NNLicensed(void);

// Implemented by Island.xm.
// The real cutout window was found (iPhone 14 Pro and later, iOS 16 and later).
BOOL NNHasDynamicIsland(void);
// Outline of the visible card in main-screen coordinates, at the size it is
// heading to (animations included). nil when no card is on screen, it is
// closing, or the reply composer covers it.
UIBezierPath *NNIslandCardOutline(void);

// Shows an already delivered notification again, as it first arrived: the island
// card when Notify Island is on, otherwise the native banner. Uses the original
// request, so content, reply and app actions are the real ones. nil shows the
// test notification. NO when it could not be shown.
BOOL NNIslandReplay(id request);

NSString *NNAppName(NSString *bundleIdentifier);
// @{title, body} of a notification request.
NSDictionary *NNNotificationText(id request);

// Implemented by Glow.xm.
// A notification controller appeared. Island always handles it first, so the
// glow already knows the card it should wrap.
void NNGlowNotificationObserved(id controller);
// "Send test notification": runs the glow with the user's real settings.
void NNGlowTest(NSString *bundleIdentifier);
// The card appeared, changed size or shape, or went away.
void NNGlowCardChanged(BOOL animated);

#ifdef __cplusplus
}
#endif
