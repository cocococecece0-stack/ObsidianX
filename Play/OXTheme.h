// SPDX-License-Identifier: GPL-3.0-only
#pragma once
#import <UIKit/UIKit.h>
#import "OXSceneView.h"

static inline UIColor *OXRGB(unsigned rgb) {
    return [UIColor colorWithRed:((rgb>>16)&255)/255. green:((rgb>>8)&255)/255. blue:(rgb&255)/255. alpha:1];
}
static inline UIColor *OXAccent(void) {
    static const unsigned colors[] = {0xa579ff,0xff445f,0x77dacb,0xffac65};
    return OXRGB(colors[MIN(3,MAX(0,OXInt(@"ox.accent",0)))]);
}
static inline UIColor *OXBase(void) { return OXRGB(OXInt(@"ox.black",0) ? 0x000000 : 0x0e0916); }
static inline UIColor *OXPanel(void) { return OXRGB(OXInt(@"ox.black",0) ? 0x17141c : 0x211833); }
static inline NSString *OXCover(void) { return OXInt(@"ox.mountains",0) ? @"OXMountains" : OXInt(@"ox.island",0) ? @"OXLandscape" : OXInt(@"ox.eclipse",0) ? @"OXEclipse" : @"OXSunset"; }
static inline void OXStyle(UIViewController *vc) {
    vc.view.backgroundColor = OXBase();
    vc.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    vc.navigationController.view.tintColor = OXAccent();
    UINavigationBarAppearance *a = [UINavigationBarAppearance new];
    [a configureWithOpaqueBackground];
    a.backgroundColor = OXBase();
    a.shadowColor = UIColor.clearColor;
    a.titleTextAttributes = @{NSForegroundColorAttributeName:UIColor.whiteColor};
    vc.navigationItem.standardAppearance = a;
    vc.navigationItem.scrollEdgeAppearance = a;
    vc.navigationItem.compactAppearance = a;
}
static inline void OXSet(NSString *key, NSInteger value) {
    [NSUserDefaults.standardUserDefaults setInteger:value forKey:key];
}
static inline void OXPush(UIViewController *owner, UIViewController *child) {
    [owner.navigationController pushViewController:child animated:!UIAccessibilityIsReduceMotionEnabled()];
}

typedef NS_ENUM(NSInteger, OXFinish) { OXPanelFace, OXPrimary, OXSelected, OXList };
@interface OXPlate : UIView
@property(nonatomic) OXFinish style;
@end
OXPlate *OXPaint(UIView *host, OXFinish style);
