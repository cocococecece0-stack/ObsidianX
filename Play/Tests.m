// Run on the macOS builder with the actual bundled compatibility artifacts.
#import "OXLocal.h"
#import "OXPolicy.h"
#define CHECK(value) do { if (!(value)) { NSLog(@"Failed at line %d", __LINE__); return 1; } } while(0)

int main(int argc, char **argv) {
    @autoreleasepool {
        CHECK(argc == 2);
        NSString *bundle = @(argv[1]);
        NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSFileManager *fm = NSFileManager.defaultManager;
        NSString *dir = [tmp stringByAppendingPathComponent:@"instance"];
        CHECK([fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil]);
        NSString *game = [tmp stringByAppendingPathComponent:@"minecraft"];
        CHECK([fm createSymbolicLinkAtPath:game withDestinationPath:dir error:nil]);
        CHECK(OXJavaForVersion(@"1.17.1")==17 && OXJavaForVersion(@"1.20.1")==17);
        CHECK(OXJavaForVersion(@"1.16.5")==8 && OXJavaForVersion(@"1.20.5")==21 && OXJavaForVersion(@"26.1")==25);
        NSString *jroot = [bundle stringByAppendingPathComponent:@"java_runtimes"];
        if ([fm fileExistsAtPath:jroot]) {
            for (NSNumber *v in @[@8,@17,@21,@25]) {
                NSString *expected = [NSString stringWithFormat:@"java-%@-openjdk",v];
                CHECK([OXFindHome(jroot,v.intValue).lastPathComponent isEqual:expected]);
            }
            CHECK([OXFindHome(jroot,16).lastPathComponent isEqual:@"java-17-openjdk"]);
            CHECK(OXFindHome(jroot,26)==nil);
        }
        CHECK([OXOfflineID(@"Steve") isEqual:@"5627dd98-e6be-3c21-b8a8-e92344183641"]);
        CHECK(![OXOfflineID(@"Steve") isEqual:OXOfflineID(@"steve")]);
        CHECK(OXValidName(@"Alex_1") && OXValidName(@"abc") && OXValidName(@"0123456789ABCDEF"));
        for (id name in @[@"", @"a", @"../x", @"Demo.a", @"A B", @"A\nB", @"12345678901234567", NSNull.null])
            CHECK(!OXValidName(name));
        NSString *path = [dir stringByAppendingPathComponent:@"Steve.json"];
        NSMutableDictionary *profile = [@{@"username":@"Steve", @"profileId":OXOfflineID(@"Steve")} mutableCopy];
        for (NSString *key in @[@"xuid", @"accessToken", @"xboxGamertag", @"refreshToken", @"expiresAt"]) {
            profile[key] = @"invalid";
            CHECK([[NSJSONSerialization dataWithJSONObject:profile options:0 error:nil] writeToFile:path atomically:YES]);
            CHECK(!OXLocalRecord(dir, @"Steve"));
            [profile removeObjectForKey:key];
        }
        for (NSString *uuid in @[OXOfflineID(@"Steve"),@"00000000-0000-0000-0000-000000000000"]) {
            profile[@"profileId"] = uuid;
            CHECK([[NSJSONSerialization dataWithJSONObject:profile options:0 error:nil] writeToFile:path atomically:YES]);
            CHECK([OXPlayers(dir) isEqual:@[@"Steve"]] && OXLocalRecord(dir,@"Steve") && !OXLocalRecord(dir,@"steve"));
        }
        CHECK([@"bad json" writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        CHECK(!OXLocalRecord(dir,@"Steve"));
        CHECK(OXVanillaURL([NSURL URLWithString:@"https://resources.download.minecraft.net/ab/test"]));
        for (NSString *bad in @[@"https://repo1.maven.org/other.jar", @"http://libraries.minecraft.net/demo",
            @"https://libraries.minecraft.net.example.org", @"https://libraries.minecraft.net:8000", @"https://a@libraries.minecraft.net"])
            CHECK(!OXVanillaURL([NSURL URLWithString:bad]));
        NSDictionary *pins = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:
            [bundle stringByAppendingPathComponent:@"OXCompat/pins.json"]] options:0 error:nil];
        CHECK(pins.count == 2);
        for (NSString *source in pins) {
            NSDictionary *pin = pins[source];
            NSString *dest = [[game stringByAppendingPathComponent:@"libraries"] stringByAppendingPathComponent:pin[@"path"]];
            CHECK([OXInstallCompat(bundle, game, source, @"bad", dest, nil) isEqual:@NO]);
            CHECK([OXInstallCompat(bundle, game, source, pin[@"sha1"], path, nil) isEqual:@NO]);
            for (int pass=0; pass<3; pass++) {
                if (pass==2) CHECK([@"corrupt" writeToFile:dest atomically:YES encoding:NSUTF8StringEncoding error:nil]);
                CHECK([OXInstallCompat(bundle, game, source, pin[@"sha1"], dest, nil) isEqual:@YES]);
                CHECK([OXDigest([NSData dataWithContentsOfFile:dest]) isEqual:pin[@"sha256"]]);
            }
        }
        CHECK([fm removeItemAtPath:tmp error:nil]);
        NSLog(@"PASS local records, UUID, URL validation, JNA/ASM install, reuse and repair");
    }
    return 0;
}
