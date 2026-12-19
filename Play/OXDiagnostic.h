// SPDX-License-Identifier: GPL-3.0-only
#pragma once
#import "OXWork.h"

// Build a support log from typed fields. Never copy chat, launch arguments,
// account records, file paths or arbitrary exception messages into an export.
static inline NSString *OXLogPart(NSString *root, NSString *path, BOOL head) {
    NSString *base = [root.stringByResolvingSymlinksInPath stringByAppendingString:@"/"];
    path = path.stringByResolvingSymlinksInPath;
    if (!base.length || ![path hasPrefix:base]) return nil;
    NSDictionary *attrs = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
    if (![attrs.fileType isEqual:NSFileTypeRegular]) return nil;
    NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
    if (!file) return nil;
    const NSUInteger limit = 128*1024;
    unsigned long long size = attrs.fileSize;
    NSData *data = nil;
    if (head || size <= limit || [file seekToOffset:size-limit error:nil])
        data = [file readDataUpToLength:limit error:nil];
    [file closeFile];
    if (!data.length) return nil;
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?:
           [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
}

static inline NSString *OXSignals(NSString *raw) {
    if (!raw.length) return @"—";
    NSArray *keys = @[@"OutOfMemoryError",@"Java heap space",@"GC overhead limit exceeded",
        @"unable to create native thread",@"Could not reserve enough space",@"memory warning",
        @"UnsupportedClassVersionError",@"NoClassDefFoundError",@"ClassNotFoundException",
        @"UnsatisfiedLinkError",@"NoSuchMethodError",@"ExceptionInInitializerError",
        @"NullPointerException",@"IllegalStateException",@"ConcurrentModificationException",
        @"StackOverflowError",@"Incompatible mods",@"ModResolutionException",@"requires version",
        @"Mixin apply failed",@"MixinTransformerError",@"MixinApplyError",@"GLFW error",
        @"GL_INVALID_OPERATION",@"GL_OUT_OF_MEMORY",@"OpenGL error",@"EGL_BAD_SURFACE",
        @"EGL_BAD_ALLOC",@"GL4ES error",@"SIGSEGV",@"SIGBUS",@"SIGABRT",@"EXC_BAD_ACCESS",
        @"JIT is not enabled",@"JLI_Launch = NULL",@"UnknownHostException",
        @"SocketTimeoutException",@"SSLHandshakeException",@"ZipException",@"AccessDeniedException",
        @"No space left on device",@"Failed to download",@"checksum mismatch"];
    NSMutableArray *flags = [NSMutableArray array];
    for (NSString *key in keys) if ([raw localizedCaseInsensitiveContainsString:key]) [flags addObject:key];
    // Only canonical platform frames with source line numbers, never free-form lines.
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:
        @"(?m)^[ \\t]*at ((?:java\\.|com\\.mojang\\.|org\\.lwjgl\\.|net\\.minecraft\\.|net\\.fabricmc\\.|org\\.spongepowered\\.)[A-Za-z0-9_.$]{1,140}\\([A-Za-z0-9_$]{1,64}\\.java:[0-9]{1,7}\\))\\s*$"
        options:0 error:nil];
    NSMutableOrderedSet *frames = [NSMutableOrderedSet orderedSet];
    [re enumerateMatchesInString:raw options:0 range:NSMakeRange(0,raw.length) usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags f, BOOL *stop) {
        if (m) [frames addObject:[raw substringWithRange:[m rangeAtIndex:1]]];
        *stop = frames.count >= 16;
    }];
    if (frames.count) [flags addObjectsFromArray:frames.array];
    return flags.count ? [flags componentsJoinedByString:@"\n"] : OXText(@"no known signatures");
}

// Return stable keys. Never pass arbitrary log lines to SwiftUI.
static inline NSDictionary *OXDiagnosis(NSString *raw) {
    if (!raw.length) return @{};
    NSArray *rules = @[
        @[@"memory",@"OutOfMemoryError|Java heap space|GC overhead limit exceeded|Could not reserve enough space"],
        @[@"java",@"UnsupportedClassVersionError|unsupported class file major version"],
        @[@"dependency",@"missing (?:mandatory )?dependenc|requires [^\\n]{1,240}(?:missing|not installed|absent)|NoClassDefFoundError"],
        @[@"mod",@"mixin(?: apply failed|transformererror|applyerror|.*exception)|incompatible mods|mod conflict|conflicts with"],
        @[@"renderer",@"GLFW error|GL_(?:INVALID|OUT_OF_MEMORY)|EGL_BAD_|OpenGL error|GL4ES error|failed to create (?:gl|window)|renderer error"]
    ];
    for (NSArray *rule in rules) {
        NSRange hit = [raw rangeOfString:rule[1] options:NSRegularExpressionSearch|NSCaseInsensitiveSearch];
        if (!hit.length) continue;
        if ([rule[0] isEqual:@"mod"] && !OXInt(@"ox.streamer",0)) {
            NSString *line = [raw substringWithRange:[raw lineRangeForRange:hit]];
            NSRegularExpression *re=[NSRegularExpression regularExpressionWithPattern:@"(?<![\\w.\\-+])[\\w][\\w.+-]{0,160}\\.jar\\b" options:NSRegularExpressionCaseInsensitive error:nil];
            NSArray *matches=[re matchesInString:line options:0 range:NSMakeRange(0,line.length)];
            if (matches.count==1) return @{@"cause":rule[0],@"jar":[line substringWithRange:[matches.firstObject range]]};
        }
        return @{@"cause":rule[0]};
    }
    return @{};
}

static inline NSString *OXVersionLabel(NSString *version) {
    if (![version isKindOfClass:NSString.class]) return @"unknown";
    BOOL fabric = [version hasPrefix:@"fabric-loader-"];
    if (fabric) version = [version componentsSeparatedByString:@"-"].lastObject;
    if (![version length] || version.length > 28 ||
        ![version rangeOfString:@"^(?:[0-9]{1,2}(?:\\.[0-9]{1,3}){1,3}(?:-(?:pre|rc)[0-9]+)?|[0-9]{2}w[0-9]{2}[a-z])$" options:NSRegularExpressionSearch].length) return @"custom";
    return fabric ? [@"Fabric " stringByAppendingString:version] : version;
}

static inline NSString *OXRecentCrash(NSString *game, NSDate *since) {
    NSString *dir = [[game stringByAppendingPathComponent:@"crash-reports"] stringByResolvingSymlinksInPath];
    if (![dir hasPrefix:[game.stringByResolvingSymlinksInPath stringByAppendingString:@"/"]]) return nil;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *best = nil;
    for (NSString *name in [fm contentsOfDirectoryAtPath:dir error:nil]) {
        if (![name.pathExtension isEqual:@"txt"]) continue;
        NSString *file = [dir stringByAppendingPathComponent:name];
        NSDictionary *a = [fm attributesOfItemAtPath:file error:nil];
        if (![a.fileType isEqual:NSFileTypeRegular] || !a.fileModificationDate) continue;
        if ([a.fileModificationDate compare:since] != NSOrderedAscending) {
            since = a.fileModificationDate; best = file;
        }
    }
    return best;
}

static inline BOOL OXNeedsInputTicks(BOOL gyro, NSUInteger pads) { return gyro || pads > 0; }
static inline NSString *OXSampleHeader(void) {
    return @"seconds,fps,cpu_percent,thermal,low_power,glfw_calls,glfw_wait_ms,memory_warning,render_est,server_est,jit_est,gc_est,worker_est,other_est,slow_33ms,stalls_100ms,longest_ms\n";
}
static inline void OXAppendSample(NSMutableArray<NSString *> *rows, NSString *line) {
    if (rows.count >= 120) [rows removeObjectsInRange:NSMakeRange(0, rows.count-119)];
    [rows addObject:line];
}

#ifdef __IPHONE_OS_VERSION_MIN_REQUIRED
#import <UIKit/UIKit.h>
void OXShareDiagnostics(UIViewController *vc, UIView *anchor);
void OXRecordLaunch(NSString *game, NSString *version, NSString *javaHome, int heap, int width, int height);
void OXRecordExit(int code);
void OXSample(NSString *line, BOOL urgent);
#endif
