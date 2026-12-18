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
    BOOL bright=self.style==OXPrimary || self.style==OXSelected;
    BOOL row=self.style==OXList;
    CGFloat cut=MIN(h*.32,bright?18:row?6:12);
    UIBezierPath *path=[UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(1,cut+1)];
    [path addLineToPoint:CGPointMake(cut+1,1)];
    [path addLineToPoint:CGPointMake(w-1,1)];
    [path addLineToPoint:CGPointMake(w-1,h-cut-1)];
    [path addLineToPoint:CGPointMake(w-cut-1,h-1)];
    [path addLineToPoint:CGPointMake(1,h-1)];
    [path closePath];
    CGContextRef ctx=UIGraphicsGetCurrentContext();
    CGContextSaveGState(ctx);
    [path addClip];
    UIColor *accent=OXAccent();
    UIColor *left=bright?OXRGB(0x7527dc):[OXPanel() colorWithAlphaComponent:.97];
    UIColor *right=bright?(OXInt(@"ox.accent",0)?accent:OXRGB(0xe4113b)):[OXBase() colorWithAlphaComponent:.86];
    NSArray *colors=@[(id)left.CGColor,(id)right.CGColor];
    CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
    CGGradientRef gradient=CGGradientCreateWithColors(space,(__bridge CFArrayRef)colors,NULL);
    CGContextDrawLinearGradient(ctx,gradient,CGPointZero,CGPointMake(w,h*.5),kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(space);
    if (bright) {
        for (int i=0;i<3;i++) {
            CGFloat x=w-6-i*10;
            UIBezierPath *slash=[UIBezierPath bezierPath];
            [slash moveToPoint:CGPointMake(x,0)];
            [slash addLineToPoint:CGPointMake(x-h*.54,h)];
            slash.lineWidth=5;
            [[UIColor.whiteColor colorWithAlphaComponent:.16-i*.04] setStroke];
            [slash stroke];
        }
    } else if (!row) {
        [[accent colorWithAlphaComponent:.78] setFill];
        UIRectFill(CGRectMake(cut,1,MIN(30,w*.23),2));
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
