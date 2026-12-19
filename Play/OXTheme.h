// SPDX-License-Identifier: GPL-3.0-only
#pragma once
#import <UIKit/UIKit.h>
#import "OXSceneView.h"

static inline UIColor *OXRGB(unsigned rgb) {
    return [UIColor colorWithRed:((rgb>>16)&255)/255. green:((rgb>>8)&255)/255. blue:(rgb&255)/255. alpha:1];
}
static inline UIColor *OXToken(NSUInteger index,unsigned fallback) {
    NSArray *colors = [NSUserDefaults.standardUserDefaults arrayForKey:@"ox.palette"];
    return OXRGB(colors.count==4 ? [colors[index] unsignedIntValue] : fallback);
}
static inline UIColor *OXRail(void) { return OXToken(0,0x150F24); }
static inline UIColor *OXStart(void) { return OXToken(1,0xE11D48); }
static inline UIColor *OXEnd(void) { return OXToken(2,0x7C3AED); }
static inline UIColor *OXAccent(void) { return OXToken(3,0x7C3AED); }
static inline CGFloat OXCornerRadius(void) { return MIN(24,MAX(0,OXInt(@"ox.radius",16))); }
static inline UIColor *OXBase(void) { return OXRGB(OXInt(@"ox.black",0) ? 0x000000 : 0x0c0913); }
static inline UIColor *OXPanel(void) { return OXRGB(OXInt(@"ox.black",0) ? 0x17141c : 0x21182c); }
static inline NSString *OXCover(void) { return OXInt(@"ox.mountains",0) ? @"OXMountains" : OXInt(@"ox.island",0) ? @"OXLandscape" : OXInt(@"ox.eclipse",0) ? @"OXEclipse" : OXInt(@"ox.sunset",0) ? @"OXSunset" : @"OXShard"; }
static inline void OXStyle(UIViewController *vc) {
    vc.view.backgroundColor = OXBase();
    vc.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    vc.navigationController.view.tintColor = OXAccent();
    UINavigationBarAppearance *a = [UINavigationBarAppearance new];
    [a configureWithOpaqueBackground];
    a.backgroundColor = OXRail();
    UIButton *back=[UIButton buttonWithType:UIButtonTypeSystem];
    [back setImage:[UIImage systemImageNamed:@"arrow.left"] forState:0];
    [back setTitle:OXText(@"  Back") forState:0];
    back.titleLabel.font=[UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    __weak UINavigationController *nav=vc.navigationController;
    if (@available(iOS 14.0,*)) {
        [back addAction:[UIAction actionWithHandler:^(UIAction *action){ [nav popViewControllerAnimated:YES]; }] forControlEvents:UIControlEventTouchUpInside];
        if(nav.viewControllers.firstObject!=vc && nav) vc.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc] initWithCustomView:back];
    }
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

typedef NS_ENUM(NSInteger, OXFinish) { OXPanelFace, OXPrimary, OXSelected, OXList, OXNav };
@interface OXPlate : UIView
@property(nonatomic) OXFinish style;
@end
OXPlate *OXPaint(UIView *host, OXFinish style);
