// GPL-3.0. Foundation-only code shared by the app and the command-line tests.
#pragma once
#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonDigest.h>

static inline BOOL OXValidName(id name) {
    if (![name isKindOfClass:NSString.class] || [name length] < 3 || [name length] > 16) return NO;
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_"];
    return [(NSString *)name rangeOfCharacterFromSet:allowed.invertedSet].location == NSNotFound;
}

static inline NSString *OXOfflineID(NSString *name) {
    NSData *bytes = [[@"OfflinePlayer:" stringByAppendingString:name] dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char uuid[CC_MD5_DIGEST_LENGTH];
    CC_MD5(bytes.bytes, (CC_LONG)bytes.length, uuid);
    uuid[6] = (uuid[6] & 15) | 0x30;
    uuid[8] = (uuid[8] & 63) | 0x80;
    return [[[NSUUID alloc] initWithUUIDBytes:uuid] UUIDString].lowercaseString;
}

static inline BOOL OXLocalRecord(NSString *dir, NSString *name) {
    if (!OXValidName(name)) return NO;
    NSString *file = [dir stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"json"]];
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:file error:nil];
    if (![attrs[NSFileType] isEqual:NSFileTypeRegular] || [attrs fileSize] > 65536) return NO;
    NSData *data = [NSData dataWithContentsOfFile:file];
    id rec = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![rec isKindOfClass:NSDictionary.class] || ![rec[@"username"] isEqual:name] ||
        rec[@"xboxGamertag"] || rec[@"xuid"] || rec[@"refreshToken"] ||
        (rec[@"accessToken"] && ![rec[@"accessToken"] isEqual:@"0"]) ||
        (rec[@"expiresAt"] && ![rec[@"expiresAt"] isEqual:@0])) return NO;
    id uuid = rec[@"profileId"];
    return !uuid || [uuid isEqual:@"00000000-0000-0000-0000-000000000000"] ||
        ([uuid isKindOfClass:NSString.class] && [[uuid lowercaseString] isEqual:OXOfflineID(name)]);
}

static inline NSArray<NSString *> *OXPlayers(NSString *dir) {
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *file in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil]) {
        NSString *name = file.stringByDeletingPathExtension;
        if ([file.pathExtension isEqual:@"json"] && OXLocalRecord(dir, name)) [result addObject:name];
    }
    return [result sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
}

static inline BOOL OXVanillaURL(NSURL *url) {
    if (!url.host.length || ![url.scheme.lowercaseString isEqual:@"https"] ||
        url.user || url.password || (url.port && url.port.intValue != 443)) return NO;
    return [@[@"piston-meta.mojang.com", @"piston-data.mojang.com", @"launcher.mojang.com",
        @"launchermeta.mojang.com", @"libraries.minecraft.net", @"resources.download.minecraft.net"]
        containsObject:url.host.lowercaseString];
}

static inline NSString *OXDigest(NSData *data) {
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, hash);
    NSMutableString *result = [NSMutableString string];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [result appendFormat:@"%02x",hash[i]];
    return result;
}

// Returns nil only for ordinary dependencies. A broken pin must fail closed.
static inline NSNumber *OXInstallCompat(NSString *bundle, NSString *game, NSString *source,
                                        NSString *sha, NSString *target, NSError **error) {
    if (![source hasPrefix:@"https://repo1.maven.org/maven2/"]) return nil;
    NSString *dir = [bundle stringByAppendingPathComponent:@"OXCompat"];
    NSData *index = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"pins.json"]];
    NSDictionary *pins = index ? [NSJSONSerialization JSONObjectWithData:index options:0 error:nil] : nil;
    NSDictionary *pin = pins[source];
    NSString *lib = [game stringByAppendingPathComponent:@"libraries"];
    if (!pin || ![sha isEqual:pin[@"sha1"]] || ![target isEqual:[lib stringByAppendingPathComponent:pin[@"path"]]]) return @NO;
    NSString *jar = [dir stringByAppendingPathComponent:target.lastPathComponent];
    NSData *bytes = [NSData dataWithContentsOfFile:jar options:0 error:error];
    if (!bytes || ![OXDigest(bytes) isEqual:pin[@"sha256"]]) return @NO;
    NSFileManager *fm = NSFileManager.defaultManager;
    // GAME_DIR is an intentional symlink to the selected instance. Only trust that first hop.
    NSString *part = game.stringByResolvingSymlinksInPath;
    for (NSString *component in [[@"libraries" stringByAppendingPathComponent:pin[@"path"]] pathComponents]) {
        part = [part stringByAppendingPathComponent:component];
        if ([[[fm attributesOfItemAtPath:part error:nil] fileType] isEqual:NSFileTypeSymbolicLink]) return @NO;
    }
    target = part;
    if (![fm createDirectoryAtPath:target.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:error]) return @NO;
    if ([[fm attributesOfItemAtPath:target error:nil] fileSize] == bytes.length &&
        [bytes isEqualToData:[NSData dataWithContentsOfFile:target]]) return @YES;
    return @([bytes writeToFile:target options:NSDataWritingAtomic error:error]);
}
