// SPDX-License-Identifier: GPL-3.0-only
#pragma once
#import <Foundation/Foundation.h>
#import <sys/utsname.h>

static inline NSString *OXText(NSString *key) {
    return [NSBundle.mainBundle localizedStringForKey:key value:key table:@"OXPlay"];
}
static inline NSInteger OXInt(NSString *key, NSInteger fallback) {
    id n = [NSUserDefaults.standardUserDefaults objectForKey:key];
    return n ? [n integerValue] : fallback;
}
static inline NSString *OXBuildLabel(void) {
    NSDictionary *info = [NSBundle mainBundle].infoDictionary;
    return [NSString stringWithFormat:@"ObsidianX %@ pre (%@)", info[@"CFBundleShortVersionString"] ?: @"?", info[@"CFBundleVersion"] ?: @"?"];
}
static inline NSString *OXHeat(NSInteger t) {
    return (@[OXText(@"Normal"),OXText(@"Warm"),OXText(@"Hot"),OXText(@"Overheating")])[MIN(3,MAX(0,t))];
}
static inline NSInteger OXJavaForVersion(NSString *version) {
    NSArray *v = [version componentsSeparatedByString:@"."];
    if (v.count < 2) return 8;
    NSInteger major = [v[0] integerValue], minor = [v[1] integerValue];
    if (major >= 26) return 25;
    if (major != 1) return 8;
    if (minor > 20 || (minor == 20 && v.count > 2 && [v[2] integerValue] >= 5)) return 21;
    return minor >= 17 ? 17 : 8;
}
static inline NSString *OXFindHome(NSString *base, int minimum) {
    for (NSNumber *n in @[@8,@17,@21,@25]) {
        if (n.intValue < minimum) continue;
        NSString *dir = [base stringByAppendingPathComponent:[NSString stringWithFormat:@"java-%@-openjdk", n]];
        BOOL ready = YES;
        for (NSString *file in @[@"release", @"lib/server/libjvm.dylib", n.intValue == 8 ? @"lib/jli/libjli.dylib" : @"lib/libjli.dylib"]) {
            NSString *path = [dir stringByAppendingPathComponent:file];
            if (![NSFileManager.defaultManager isReadableFileAtPath:path] ||
                ![[NSFileManager.defaultManager attributesOfItemAtPath:path error:nil] fileSize]) ready = NO;
        }
        if (ready) return dir;
    }
    return nil;
}
