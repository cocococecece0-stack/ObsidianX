// SPDX-License-Identifier: GPL-3.0-only
#import "OXTheme.h"

// One retained backing per visible shape. No display link, blur pass or animation loop.
@implementation OXPlate
- (instancetype)initWithFrame:(CGRect)rect {
    if ((self=[super initWithFrame:rect])) {
        self.opaque=NO;
        self.userInteractionEnabled=NO;
        self.contentMode=UIViewContentModeRedraw;
    }
    return self;
}
- (void)setStyle:(OXFinish)value {
    _style=value;
    [self setNeedsDisplay];
}
- (void)drawRect:(CGRect)dirty {
    CGFloat w=self.bounds.size.width, h=self.bounds.size.height;
    if (w<4 || h<4) return;
    if (self.style==OXNav) return;
    BOOL bright=self.style==OXPrimary || self.style==OXSelected;
    BOOL row=self.style==OXList;
    UIBezierPath *path=[UIBezierPath bezierPathWithRoundedRect:CGRectInset(self.bounds,1,1) cornerRadius:row?12:MIN(18,h*.38)];
    CGContextRef ctx=UIGraphicsGetCurrentContext();
    CGContextSaveGState(ctx);
    [path addClip];
    UIColor *left=bright?OXRGB(0xb12062):[OXPanel() colorWithAlphaComponent:.91];
    UIColor *right=bright?(OXInt(@"ox.accent",0)?OXAccent():OXRGB(0xf02b47)):[OXPanel() colorWithAlphaComponent:.68];
    NSArray *colors=@[(id)left.CGColor,(id)right.CGColor];
    CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
    CGGradientRef gradient=CGGradientCreateWithColors(space,(__bridge CFArrayRef)colors,NULL);
    CGContextDrawLinearGradient(ctx,gradient,CGPointZero,CGPointMake(w,h*.5),kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(space);
    if (bright) {
        [[UIColor.whiteColor colorWithAlphaComponent:.14] setFill];
        UIRectFill(CGRectMake(0,1,w,1.2));
    }
    CGContextRestoreGState(ctx);
    [[UIColor.whiteColor colorWithAlphaComponent:bright?.38:.13] setStroke];
    path.lineWidth=1;
    [path stroke];
}
@end

OXPlate *OXPaint(UIView *host, OXFinish style) {
    OXPlate *plate=nil;
    for (UIView *child in host.subviews) {
        if ([child isKindOfClass:OXPlate.class]) { plate=(OXPlate *)child; break; }
    }
    if (!plate) {
        plate=[[OXPlate alloc] initWithFrame:host.bounds];
        plate.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        // UIButton may move its image view to index zero during layout.
        // Keep the plate behind all content even if UIKit reorders subviews.
        plate.layer.zPosition=-1;
        [host insertSubview:plate atIndex:0];
    }
    host.backgroundColor=UIColor.clearColor;
    host.layer.borderWidth=0;
    host.layer.cornerRadius=0;
    plate.style=style;
    return plate;
}
