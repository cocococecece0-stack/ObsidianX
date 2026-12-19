// SPDX-License-Identifier: GPL-3.0-only
#pragma once
#import <Foundation/Foundation.h>
#import <sys/utsname.h>
#import "OXEngine.h"

static inline NSString *OXText(NSString *key) {
    NSString *code=[NSUserDefaults.standardUserDefaults stringForKey:@"ox.ui.language"];
    NSBundle *bundle=NSBundle.mainBundle;
    if (code && [@[@"en",@"ru",@"uk"] containsObject:code]) {
        NSString *path=[bundle pathForResource:code ofType:@"lproj"];
        if (path) bundle=[NSBundle bundleWithPath:path] ?: bundle;
    }
    return [bundle localizedStringForKey:key value:key table:@"OXPlay"];
}
static inline NSInteger OXInt(NSString *key, NSInteger fallback) {
    id n = [NSUserDefaults.standardUserDefaults objectForKey:key];
    return n ? [n integerValue] : fallback;
}
static inline int OXRenderScale(int configured) {
    return OXRenderPercent(NSProcessInfo.processInfo.physicalMemory>>20,configured,OXInt(@"ox.manualScale",0));
}
static inline int OXTargetFPS(void) {
    return OXDefaultFPS((int)OXInt(@"ox.power",0),(int)OXInt(@"ox.video.fps",0),NSProcessInfo.processInfo.physicalMemory>>20);
}
static inline void OXSetDrawPolicy(void) {
    struct utsname device={0};
    uname(&device);
    if (OXSafeDraw(device.machine)) setenv("OX_A13_DRAW_ELEMENTS","1",1);
    else unsetenv("OX_A13_DRAW_ELEMENTS");
}
static inline NSString *OXBuildLabel(void) {
    NSDictionary *info = [NSBundle mainBundle].infoDictionary;
    return [NSString stringWithFormat:@"ObsidianX %@ pre (%@)", info[@"CFBundleShortVersionString"] ?: @"?", info[@"CFBundleVersion"] ?: @"?"];
}
static inline NSString *OXHeat(NSInteger t) {
    return (@[OXText(@"Normal"),OXText(@"Warm"),OXText(@"Hot"),OXText(@"Overheating")])[MIN(3,MAX(0,t))];
}
static inline NSArray<NSURL *> *OXRepositories(NSURL *url) {
    if (![url.scheme isEqual:@"https"] || url.user || url.password || url.port || url.query || url.fragment ||
        ![url.path hasSuffix:@".jar"] || [url.path containsString:@".."] ||
        ![url.path rangeOfString:@"^/[A-Za-z0-9_+./-]+$" options:NSRegularExpressionSearch].length) return @[];
    if ([url.host isEqual:@"maven.fabricmc.net"]) {
        return @[url,[NSURL URLWithString:[@"https://maven2.fabricmc.net" stringByAppendingString:url.path]],
                    [NSURL URLWithString:[@"https://bmclapi2.bangbang93.com/maven" stringByAppendingString:url.path]]];
    }
    return [@[@"maven.quiltmc.org",@"maven.minecraftforge.net",@"maven.neoforged.net",@"repo.maven.apache.org"] containsObject:url.host] ? @[url] : @[];
}

static inline NSString *OXIntermediaryPin(NSString *path) {
    return (@{@"net/fabricmc/intermediary/1.20.1/intermediary-1.20.1.jar":@"97d0bff94981e37bd7a4362deee53c9a84e3fb21",
              @"net/fabricmc/intermediary/1.20.5/intermediary-1.20.5.jar":@"a412caad38f7036f6149ef936d3014b823ea349a"})[path];
}
static inline NSInteger OXJavaForVersion(NSString *version) {
    if ([version hasPrefix:@"fabric-loader-"] || [version hasPrefix:@"quilt-loader-"]) version=[version componentsSeparatedByString:@"-"].lastObject;
    else if ([version containsString:@"-forge-"]) version=[version componentsSeparatedByString:@"-"].firstObject;
    else if ([version hasPrefix:@"neoforge-"]) {
        NSArray *parts=[[version substringFromIndex:9] componentsSeparatedByString:@"."];
        if (parts.count>=2) version=[NSString stringWithFormat:@"1.%@.%@",parts[0],parts[1]];
    }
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
