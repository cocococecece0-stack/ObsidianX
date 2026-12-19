// Run on the macOS builder with the actual bundled compatibility artifacts.
#import "OXLocal.h"
#import "OXDiagnostic.h"
#define CHECK(value) do { if (!(value)) { NSLog(@"Failed at line %d", __LINE__); return 1; } } while(0)

int main(int argc, char **argv) {
    @autoreleasepool {
        CHECK(argc == 2);
        CHECK(OXRenderPercent(4096,100,false)==75 && OXRenderPercent(3072,75,false)==75);
        CHECK(OXRenderPercent(4096,100,true)==100 && OXRenderPercent(6144,100,false)==100);
        CHECK(OXSafeDraw("iPhone12,3") && OXSafeDraw("iPhone12,8") && !OXSafeDraw("iPhone13,3"));
        CHECK(OXApplyLight(true,false) && !OXApplyLight(true,true));
        CHECK([OXSampleHeader() componentsSeparatedByString:@","].count==17);
        CHECK(OXRepositories([NSURL URLWithString:@"https://maven.fabricmc.net/net/fabricmc/a.jar"]).count==3);
        CHECK(!OXRepositories([NSURL URLWithString:@"https://maven.fabricmc.net.evil.invalid/a.jar"]).count);
        CHECK(!OXRepositories([NSURL URLWithString:@"https://maven.fabricmc.net/a/../b.jar"]).count);
        CHECK(OXIntermediaryPin(@"net/fabricmc/intermediary/1.20.5/intermediary-1.20.5.jar").length==40);
        CHECK(OXJavaForVersion(@"quilt-loader-0.26.4-1.20.5")==21 && OXJavaForVersion(@"neoforge-20.4.1")==17);
        OXPacer pacer={0};
        for(int i=1;i<=40;i++) CHECK(OXExcessDelay(&pacer,i/60.,60)==0);
        for(int i=1;i<=4;i++) {
            double delay=OXExcessDelay(&pacer,40/60.+i/120.,60);
            CHECK(i==4 ? delay>.008 : delay==0);
        }
        CHECK(OXExcessDelay(&pacer,2,60)==0 && !pacer.fast);
        for(int i=1;i<=40;i++) CHECK(OXExcessDelay(&pacer,2+i/120.,120)==0);
        CHECK(OXPlan(3000,6,0).cpus==2 && OXPlan(5800,6,0).cpus==4);
        CHECK(OXPlan(8192,6,2).cpus==2 && OXPlan(8192,6,2).chunkWorkers==1);
        OXResources small=OXPlan(3769,6,0);
        CHECK(OXDefaultFPS(1,260,4096)==45 && OXDefaultFPS(0,0,4096)==60);
        CHECK(OXDefaultFPS(2,260,4096)==60 && OXDefaultFPS(2,0,6144)==120);
        CHECK(OXDefaultFPS(0,35,4096)==35 && OXFrameLimit(35,2,45)==35);
        CHECK(OXFrameLimit(60,2,45)==45 && OXFrameLimit(45,1,30)==45 && OXFrameLimit(120,3,30)==30);
        CHECK(OXProfileHeap(small,512,4096,2)==1024 && OXProfileHeap(small,512,1400,2)==752);
        CHECK([OXDiagnosis(@"OutOfMemoryError")[@"cause"] isEqual:@"memory"]);
        CHECK([OXDiagnosis(@"UnsupportedClassVersionError")[@"cause"] isEqual:@"java"]);
        CHECK([OXDiagnosis(@"Mixin apply failed: bad-mod.jar")[@"jar"] isEqual:@"bad-mod.jar"]);
        CHECK(!OXDiagnosis(@"Mixin apply failed: a.jar b.jar")[@"jar"]);
        CHECK([OXDiagnosis(@"EGL_BAD_SURFACE")[@"cause"] isEqual:@"renderer"]);
        CHECK([OXDiagnosis(@"missing dependency")[@"cause"] isEqual:@"dependency"]);
        CHECK(OXAutoHeap(small,942,1400)==752 && OXAutoHeap(small,942,0)==942);
        CHECK(OXAutoHeap(small,942,1100)==0 && OXAutoHeap(small,2048,4096)==1024);
        for (int w=568;w<=1366;w+=25) for (int compact=0;compact<=1;compact++) {
            int h=w/2;
            OXScene scene=OXCompose(w,h,compact);
            CHECK(scene.nodes[OXControlsNav].x+scene.nodes[OXControlsNav].w<scene.nodes[OXPlay].x);
            CHECK(scene.nodes[OXVersion].y+scene.nodes[OXVersion].h<scene.nodes[OXPlay].y);
            CHECK(scene.nodes[OXStats].x>scene.nodes[OXPlay].x+scene.nodes[OXPlay].w);
            for (int i=0;i<OXNodeCount;i++) {
                OXRect r=scene.nodes[i];
                CHECK(r.x>=0 && r.y>=0 && r.x+r.w<=w && r.y+r.h<=h);
            }
        }
        NSString *bundle = @(argv[1]);
        NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSFileManager *fm = NSFileManager.defaultManager;
        NSString *dir = [tmp stringByAppendingPathComponent:@"instance"];
        CHECK([fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil]);
        NSString *game = [tmp stringByAppendingPathComponent:@"minecraft"];
        CHECK([fm createSymbolicLinkAtPath:game withDestinationPath:dir error:nil]);
        CHECK(OXProcessorBudget(0,4000000000ULL,6)==3);
        CHECK(OXProcessorBudget(0,8000000000ULL,6)==5 && OXProcessorBudget(1,4000000000ULL,6)==0);
        CHECK(OXProcessorBudget(2,4000000000ULL,6)==2 && OXProcessorBudget(4,4000000000ULL,3)==3);
        CHECK(OXWorkerArguments(0,nil).count==0 && OXWorkerArguments(3,@"-XX:ActiveProcessorCount=4").count==0);
        CHECK(OXWorkerArguments(3,@"-Dmax.bg.threads=5").count==2);
        [NSUserDefaults.standardUserDefaults setInteger:1 forKey:@"ox.background"];
        CHECK([OXWorkerArguments(4,nil) containsObject:@"-Dmax.bg.threads=1"]);
        [NSUserDefaults.standardUserDefaults setInteger:3 forKey:@"ox.background"];
        CHECK([OXWorkerArguments(3,nil) containsObject:@"-Dmax.bg.threads=2"]);
        [NSUserDefaults.standardUserDefaults removeObjectForKey:@"ox.background"];
        CHECK(OXThreadGroup("Render thread")==0 && OXThreadGroup("Server thread")==1);
        CHECK(OXThreadGroup("C2 CompilerThread0")==2 && OXThreadGroup("GC Thread#2")==3);
        CHECK(OXThreadGroup("Worker-Main-2")==4 && OXThreadGroup("private name")==5);
        CHECK([OXThreadSample() componentsSeparatedByString:@","].count==7);
        NSLog(@"PASS automatic Java worker budget, overrides and thread groups");
        CHECK(!OXNeedsInputTicks(NO,0) && OXNeedsInputTicks(YES,0) && OXNeedsInputTicks(NO,1));
        CHECK([OXVersionLabel(@"fabric-loader-0.16.9-1.20.1") isEqual:@"Fabric 1.20.1"]);
        CHECK([OXVersionLabel(@"Nick.Secret") isEqual:@"custom"]);
        NSString *private = @"[CHAT] Nick at 192.0.2.5\n--accessToken Secret --uuid 123\njava.lang.OutOfMemoryError: Java heap space\n\tat net.minecraft.Main.start(Main.java:70)\n/Users/Nick/world";
        NSString *safe = OXSignals(private);
        CHECK([safe containsString:@"OutOfMemoryError"] && [safe containsString:@"Main.java:70"]);
        for (NSString *word in @[@"Nick",@"Secret",@"192.0.2",@"123",@"CHAT",@"/Users/"]) CHECK(![safe containsString:word]);
        NSMutableArray *rows = [NSMutableArray array];
        for (int i=0;i<250;i++) OXAppendSample(rows,@(i).stringValue);
        CHECK(rows.count==120 && [rows.firstObject isEqual:@"130"] && [rows.lastObject isEqual:@"249"]);
        NSString *crashes = [dir stringByAppendingPathComponent:@"crash-reports"];
        CHECK([fm createDirectoryAtPath:crashes withIntermediateDirectories:YES attributes:nil error:nil]);
        NSString *log = [crashes stringByAppendingPathComponent:@"one.txt"];
        NSString *pad = [@"X" stringByPaddingToLength:160000 withString:@"X" startingAtIndex:0];
        CHECK([[pad stringByAppendingString:private] writeToFile:log atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        CHECK([OXRecentCrash(dir,NSDate.distantPast) isEqual:log.stringByResolvingSymlinksInPath]);
        CHECK(!OXRecentCrash(dir,NSDate.distantFuture));
        CHECK(![OXLogPart(dir,log,YES) containsString:@"Secret"]);
        CHECK([OXLogPart(dir,log,NO) hasSuffix:private]);
        CHECK(!OXLogPart(crashes,[tmp stringByAppendingPathComponent:@"outside"],NO));
        CHECK(!OXLogPart(crashes,dir,NO));
        CHECK([fm removeItemAtPath:crashes error:nil]);
        NSLog(@"PASS share privacy, crash window, bounded history and input demand");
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
