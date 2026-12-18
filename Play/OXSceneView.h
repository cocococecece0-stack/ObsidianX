// SPDX-License-Identifier: GPL-3.0-only
#pragma once
#import <UIKit/UIKit.h>
#import <ImageIO/ImageIO.h>
#import "OXEngine.h"
#import "OXPolicy.h"

static inline UIImage *OXLoadArt(NSString *asset, int limit) {
    NSURL *url=[NSBundle.mainBundle URLForResource:asset withExtension:@"png"];
    if (!url) return nil;
    CGImageSourceRef source=CGImageSourceCreateWithURL((__bridge CFURLRef)url,NULL);
    if (!source) return nil;
    NSDictionary *opts=@{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
                         (id)kCGImageSourceThumbnailMaxPixelSize:@(limit),
                         (id)kCGImageSourceShouldCacheImmediately:@YES};
    CGImageRef frame=CGImageSourceCreateThumbnailAtIndex(source,0,(__bridge CFDictionaryRef)opts);
    CFRelease(source);
    if (!frame) return nil;
    UIImage *image=[UIImage imageWithCGImage:frame];
    CGImageRelease(frame);
    return image;
}
static inline OXResources OXDevicePlan(void) {
    NSProcessInfo *p=NSProcessInfo.processInfo;
    return OXPlan(p.physicalMemory>>20,(int)p.processorCount,(int)p.thermalState);
}
static inline void OXPlaceNodes(CGRect safe,BOOL compact,NSArray<UIView *> *views) {
    OXScene scene=OXCompose(safe.size.width,safe.size.height,compact);
    NSCAssert(views.count==OXNodeCount,@"Incomplete launcher scene");
    for (NSUInteger i=0;i<MIN(views.count,OXNodeCount);i++){
        OXRect n=scene.nodes[i];
        CGRect target=CGRectIntegral(CGRectMake(safe.origin.x+n.x,safe.origin.y+n.y,n.w,n.h));
        if (!CGRectEqualToRect(views[i].frame,target)) views[i].frame=target;
    }
}
