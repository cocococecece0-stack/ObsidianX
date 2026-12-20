// ObsidianX Play • GPL-3.0
#import "LauncherNewsViewController.h"
#import <arpa/inet.h>
#import "LauncherNavigationController.h"
#import "LauncherPreferences.h"
#import "LauncherProfilesViewController.h"
#import "OXSettings.h"
#import "OXTheme.h"
#import "OXDiagnostic.h"
#import "OXStudio.h"
#import "OXCatalog.h"
#import "OXLocal.h"
#import "utils.h"
#import "PLProfiles.h"
#import "authenticator/BaseAuthenticator.h"

@interface LauncherNavigationController (OXActions)
- (void)enterModInstallerWithPath:(NSString *)path hitEnterAfterWindowShown:(BOOL)enter;
- (void)performInstallOrShowDetails:(id)sender;
- (void)reloadProfileList;
- (BOOL)oxIsBusy;
- (void)oxCancelDownload;
- (BOOL)oxReady;
- (void)oxLaunchServer:(NSString *)address;
@end

static void OXMessage(UIViewController *vc, NSString *text) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:OXText(@"Profile") message:text preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [vc presentViewController:a animated:YES completion:nil];
}

static NSString *OXDirectory(void) {
    return [NSString stringWithFormat:@"%s/accounts", getenv("AME_HOME")];
}
static void OXSelect(UIViewController *vc, NSString *name) {
    if ([vc.navigationController isKindOfClass:LauncherNavigationController.class] &&
        [(LauncherNavigationController *)vc.navigationController oxIsBusy]) return;
    NSString *dir = OXDirectory();
    BaseAuthenticator *previous = BaseAuthenticator.current;
    NSString *filename = [name stringByAppendingPathExtension:@"json"];
    NSArray *files = [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:nil];
    for (NSString *item in files) {
        if ([item caseInsensitiveCompare:filename] == NSOrderedSame && ![item isEqual:filename]) {
            OXMessage(vc, OXText(@"Name already saved with different casing. Select it from the list."));
            return;
        }
    }
    void (^selected)(void) = ^{
        setPrefObject(@"internal.selected_account", name);
        [[NSNotificationCenter defaultCenter] postNotificationName:@"OXPlayerChanged" object:nil];
        [vc.navigationController.view setNeedsLayout];
    };
    if ([files containsObject:filename] ||
        [NSFileManager.defaultManager fileExistsAtPath:[dir stringByAppendingPathComponent:filename]]) {
        if (!OXLocalRecord(dir, name) || ![[BaseAuthenticator loadSavedName:name] isKindOfClass:LocalAuthenticator.class]) {
            BaseAuthenticator.current = previous;
            OXMessage(vc, OXText(@"File busy or damaged. Data preserved. Choose another name."));
            return;
        }
        selected();
        return;
    }
    NSError *error = nil;
    if (![NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:&error]) {
        OXMessage(vc, error.localizedDescription); return;
    }
    LocalAuthenticator *player = [[LocalAuthenticator alloc] initWithInput:name];
    [player loginWithCallback:^(id status, BOOL success) {
        if (!success) { BaseAuthenticator.current = previous; return; }
        selected();
    }];
}
static void OXNew(UIViewController *vc) {
    if ([vc.navigationController isKindOfClass:LauncherNavigationController.class] &&
        [(LauncherNavigationController *)vc.navigationController oxIsBusy]) {
        OXMessage(vc, OXText(@"Wait for the download to finish."));
        return;
    }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:OXText(@"Local profiles")
        message:nil
        preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = OXText(@"Name · 3–16 (A–Z, 0–9, _)");
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.keyboardType = UIKeyboardTypeASCIICapable;
        field.accessibilityIdentifier = @"ox.nickname";
    }];
    __weak UIAlertController *weakAlert = a;
    [a addAction:[UIAlertAction actionWithTitle:OXText(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:OXText(@"Select") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *name = weakAlert.textFields.firstObject.text;
        name = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (OXValidName(name)) OXSelect(vc, name);
            else OXMessage(vc, OXText(@"Use 3–16 Latin letters, digits or underscores."));
        });
    }]];
    [vc presentViewController:a animated:YES completion:nil];
}

void OXChoose(UIViewController *vc) {
    if ([vc.navigationController isKindOfClass:LauncherNavigationController.class] &&
        [(LauncherNavigationController *)vc.navigationController oxIsBusy]) {
        OXMessage(vc, OXText(@"Wait for the download to finish.")); return;
    }
    NSArray *names = OXPlayers(OXDirectory());
    if (!names.count) { OXNew(vc); return; }
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:OXText(@"Local profiles")
        message:OXText(@"Worlds stay in the instance. Your name determines your UUID.") preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSString *name in names) {
        NSString *title = [name isEqual:BaseAuthenticator.current.authData[@"username"]] ?
            [@"✓  " stringByAppendingString:name] : name;
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
            OXSelect(vc, name);
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:OXText(@"Create profile") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
        dispatch_async(dispatch_get_main_queue(), ^{ OXNew(vc); });
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:OXText(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = vc.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(vc.view.bounds),CGRectGetMidY(vc.view.bounds),1,1);
    [vc presentViewController:sheet animated:YES completion:nil];
}

#import "OXPolicy.h"

// Accept DNS, IPv4 and bracketed IPv6. No URL credentials, paths or flags.
static BOOL OXEndpoint(NSString *address) {
    if (![address isKindOfClass:NSString.class] || !address.length || address.length>259 ||
        ![address canBeConvertedToEncoding:NSASCIIStringEncoding] ||
        [address rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location!=NSNotFound) return NO;
    NSString *port=nil;
    if ([address hasPrefix:@"["]) {
        NSRange end=[address rangeOfString:@"]"];
        if (end.location==NSNotFound) return NO;
        NSString *literal=[address substringWithRange:NSMakeRange(1,end.location-1)];
        struct in6_addr ip;
        if (inet_pton(AF_INET6,literal.UTF8String,&ip)!=1) return NO;
        NSString *suffix=[address substringFromIndex:NSMaxRange(end)];
        if (suffix.length) {
            if (![suffix hasPrefix:@":"]) return NO;
            port=[suffix substringFromIndex:1];
        }
    } else {
        NSArray *parts=[address componentsSeparatedByString:@":"];
        if (parts.count>2) return NO;
        if (parts.count==2) port=parts.lastObject;
        NSString *host=parts.firstObject;
        if (!host.length || host.length>253) return NO;
        if ([[NSPredicate predicateWithFormat:@"SELF MATCHES %@",@"[0-9.]+"] evaluateWithObject:host]) {
            struct in_addr ip;
            if (inet_pton(AF_INET,host.UTF8String,&ip)!=1) return NO;
        } else {
            NSPredicate *valid=[NSPredicate predicateWithFormat:@"SELF MATCHES %@",@"[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?"];
            for (NSString *part in [host componentsSeparatedByString:@"."]) if (![valid evaluateWithObject:part]) return NO;
        }
    }
    return !port || ([[NSPredicate predicateWithFormat:@"SELF MATCHES %@",@"[0-9]{1,5}"] evaluateWithObject:port] &&
                     port.integerValue>0 && port.integerValue<=65535);
}

static NSString *OXReleaseID(NSString *version) {
    return [version hasPrefix:@"fabric-loader-"] ? [version componentsSeparatedByString:@"-"].lastObject : version;
}

static BOOL OXQuickPlayVersion(NSString *version) {
    return version.length && [[NSPredicate predicateWithFormat:@"SELF MATCHES %@",@"1[.](20|21)([.][0-9]+)?"]
                               evaluateWithObject:OXReleaseID(version)];
}

@interface OXShell : NSObject
- (instancetype)initWithCall:(NSDictionary *(^)(NSString *, NSDictionary *))call;
- (UIViewController *)controller;
- (void)update:(NSDictionary *)data;
- (void)show:(NSString *)route;
@end

extern NSDictionary *OXReadPads(BOOL reset);
extern NSString *OXWritePads(NSData *data);
extern NSDictionary *OXManageFiles(NSDictionary *request, BOOL toggle);
extern NSString *OXCommitProfile(NSDictionary *item);

@interface LauncherNewsViewController ()
@property(nonatomic,strong) OXShell *shell;
@property(nonatomic,strong) UIViewController *host;
@property(nonatomic,strong) NSTimer *timer;
@end

@implementation LauncherNewsViewController
- (NSString *)imageName { return @"MenuNews"; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title=@"ObsidianX";
    __weak typeof(self) weakSelf=self;
    self.shell=[[OXShell alloc] initWithCall:^NSDictionary *(NSString *action, NSDictionary *data) {
        return [weakSelf performAction:action data:data] ?: @{};
    }];
    self.host=[self.shell controller];
    [self addChildViewController:self.host];
    self.host.view.frame=self.view.bounds;
    self.host.view.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:self.host.view];
    [self.host didMoveToParentViewController:self];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(playerChanged:) name:@"OXPlayerChanged" object:nil];
}
- (void)playerChanged:(NSNotification *)n { [self refresh]; }
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:animated];
    [self.navigationController setToolbarHidden:YES animated:animated];
    [self refresh];
    __weak typeof(self) weakSelf=self;
    [self.timer invalidate];
    self.timer=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer){
        typeof(self) owner=weakSelf;
        if (!owner) { [timer invalidate]; return; }
        [owner.shell update:[owner status]];
    }];
    self.timer.tolerance=.25;
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.timer invalidate]; self.timer=nil;
    [self.navigationController setNavigationBarHidden:NO animated:animated];
}
- (NSDictionary *)status {
    LauncherNavigationController *nav=(id)self.navigationController;
    BOOL busy=[nav oxIsBusy], ready=[nav oxReady];
    NSString *version=OXReleaseID(PLProfiles.current.selectedProfile[@"lastVersionId"]);
    NSInteger requested=[PLProfiles.current.selectedProfile[@"javaVersion"] integerValue];
    static NSPredicate *releasePattern;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        releasePattern=[NSPredicate predicateWithFormat:@"SELF MATCHES %@",@"[0-9]+[.][0-9]+([.][0-9]+)?"];
    });
    BOOL numbered=version.length && [releasePattern evaluateWithObject:version];
    NSInteger minimum=numbered ? OXJavaForVersion(version) : 0;
    NSString *runtime=minimum ? [NSString stringWithFormat:@"Java %ld",(long)MAX(requested,minimum)] : OXText(@"Java Auto");
    NSString *jit=isJITEnabled(false) ? OXText(@"JIT active") : OXText(@"JIT required");
    NSInteger heat=NSProcessInfo.processInfo.thermalState;
    NSString *thermal=(@[OXText(@"Normal"),OXText(@"Warm"),OXText(@"Hot"),OXText(@"Critical")])[MIN(3,MAX(0,heat))];
    NSString *text=[NSString stringWithFormat:@"%@ · %@%@",runtime,jit,
        OXInt(@"ox.hideStats",0) ? @"" : [@" · " stringByAppendingString:thermal]];
    if (OXInt(@"ox.cacheOnly",0)) text=[text stringByAppendingString:OXText(@" · Cache only")];
    if (!ready) text=OXText(@"Checking versions…");
    if (busy) text=[NSString stringWithFormat:OXText(@"Downloading %.0f%%"),nav.progressViewMain.progress*100];
    return @{@"progress":@(nav.progressViewMain.progress),@"jit":jit,@"busy":@(busy),@"ready":@(ready),@"status":text};
}
- (NSInteger)limit { return MAX(640,MIN(4096,(NSInteger)(NSProcessInfo.processInfo.physicalMemory>>21))); }
- (NSDictionary *)snapshot {
    PLProfiles *profiles=PLProfiles.current;
    NSMutableDictionary *versions=[NSMutableDictionary dictionary], *renderers=[NSMutableDictionary dictionary];
    for (NSString *name in profiles.profiles) versions[name]=profiles.profiles[name][@"lastVersionId"] ?: @"";
    NSArray *keys=getRendererKeys(NO), *names=getRendererNames(NO);
    for (NSUInteger i=0;i<MIN(keys.count,names.count);i++) renderers[keys[i]]=names[i];
    NSString *renderer=[PLProfiles resolveKeyForCurrentProfile:@"renderer"] ?: @"auto";
    if (!renderers[renderer]) renderers[renderer]=renderer;
    NSString *preset=@"";
    int scale=getPrefFloat(@"control.button_scale"),speed=getPrefFloat(@"control.mouse_speed"),press=getPrefFloat(@"control.press_duration");
    if (scale==80 && speed==65 && press==240) preset=@"Quick";
    if (scale==100 && speed==100 && press==400) preset=@"Classic";
    if (scale==125 && speed==85 && press==450) preset=@"Large";
    NSMutableDictionary *d=[[self status] mutableCopy];
    [d addEntriesFromDictionary:@{@"names":[versions.allKeys sortedArrayUsingSelector:@selector(localizedStandardCompare:)],
        @"compact":@(!!OXInt(@"ox.compact",0)),@"hideStats":@(!!OXInt(@"ox.hideStats",0)),
        @"cover":[OXCover() isEqual:@"OXShard"] ? @"OXFortress" : OXCover(),
        @"versions":versions,@"selected":profiles.selectedProfileName ?: @"",
        @"user":BaseAuthenticator.current.authData[@"username"] ?: @"",
        @"hud":@(!!OXInt(@"ox.hud",1)),@"logs":@(getPrefBool(@"general.debug_logging")),
        @"auto":@(getPrefBool(@"java.auto_ram")),@"limit":@([self limit]),@"ram":@((int)getPrefFloat(@"java.allocated_memory")),
        @"java":[PLProfiles resolveKeyForCurrentProfile:@"javaVersion"] ?: @"0",
        @"args":[PLProfiles resolveKeyForCurrentProfile:@"javaArgs"] ?: @"",
        @"renderer":renderer,@"renderers":renderers,@"input":preset}];
    return d;
}
- (void)refresh { [self.shell update:[self snapshot]]; }

- (NSDictionary *)performAction:(NSString *)action data:(NSDictionary *)d {
    LauncherNavigationController *nav=(id)self.navigationController;
    if ([action isEqual:@"folder"] || [action isEqual:@"signals"]) {
        if (!getenv("GAME_DIR")) return @{};
        NSDictionary *item=PLProfiles.current.profiles[d[@"name"] ?: PLProfiles.current.selectedProfileName];
        if (!item) return @{};
        NSString *game=item[@"gameDir"] ?: @".";
        if (!game.length || ![game isEqual:game.lastPathComponent] || [game isEqual:@".."] || [game containsString:@"/"]) return @{};
        NSString *base=[@(getenv("GAME_DIR")) stringByResolvingSymlinksInPath];
        NSString *dir=[[base stringByAppendingPathComponent:game] stringByStandardizingPath];
        if (![dir isEqual:dir.stringByResolvingSymlinksInPath]) return @{};
        if ([action isEqual:@"folder"]) return @{@"path":dir,@"major":@(MAX([item[@"javaVersion"] integerValue],OXJavaForVersion(item[@"lastVersionId"] ?: @"")))};
        NSString *launcher=@(getenv("AME_HOME"));
        NSString *gameLog=OXLogPart(dir,[dir stringByAppendingPathComponent:@"logs/latest.log"],NO);
        NSString *nativeLog=OXLogPart(launcher,[launcher stringByAppendingPathComponent:@"latestlog.old.txt"],NO);
        NSDate *modified=[NSFileManager.defaultManager attributesOfItemAtPath:[dir stringByAppendingPathComponent:@"logs/latest.log"] error:nil].fileModificationDate;
        NSString *report=OXRecentCrash(dir,modified ? [modified dateByAddingTimeInterval:-60] : NSDate.distantPast);
        NSString *crash=report ? OXLogPart(dir,report,YES) : nil;
        NSDictionary *doctor=OXDiagnosis(crash);
        if (!doctor.count) doctor=OXDiagnosis(gameLog);
        if (!doctor.count && !gameLog.length) doctor=OXDiagnosis(nativeLog);
        return @{@"text":OXSignals([NSString stringWithFormat:@"%@\n%@\n%@",crash ?: @"",gameLog ?: @"",nativeLog ?: @""]),@"doctor":doctor};
    }
    if ([action isEqual:@"preview"]) {
        NSString *game=[PLProfiles resolveKeyForCurrentProfile:@"gameDir"];
        if (!getenv("GAME_DIR") || !game.length || ![game isEqual:game.lastPathComponent] || [game isEqual:@".."]) return @{};
        NSString *root=[@(getenv("GAME_DIR")) stringByResolvingSymlinksInPath];
        NSString *folder=[[[root stringByAppendingPathComponent:game] stringByAppendingPathComponent:@"screenshots"] stringByStandardizingPath];
        if (![folder isEqual:folder.stringByResolvingSymlinksInPath]) return @{};
        NSArray *files=[NSFileManager.defaultManager contentsOfDirectoryAtPath:folder error:nil];
        for (NSString *name in [[files sortedArrayUsingSelector:@selector(compare:)] reverseObjectEnumerator]) {
            if (![name.lowercaseString hasSuffix:@".png"]) continue;
            NSString *path=[folder stringByAppendingPathComponent:name];
            if (![path isEqual:path.stringByResolvingSymlinksInPath]) continue;
            CGImageSourceRef src=CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path],NULL);
            if (!src) break;
            NSDictionary *opts=@{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(id)kCGImageSourceThumbnailMaxPixelSize:@1280};
            CGImageRef cg=CGImageSourceCreateThumbnailAtIndex(src,0,(__bridge CFDictionaryRef)opts);
            CFRelease(src);
            if (!cg) break;
            UIImage *image=[UIImage imageWithCGImage:cg];
            CGImageRelease(cg);
            return @{@"image":image};
        }
        return @{};
    }
    if ([action isEqual:@"art"]) {
        NSString *asset=d[@"asset"];
        if (![(@[@"OXShard",@"OXSunset",@"OXLandscape",@"OXMountains",@"OXEclipse",@"OXFortress",@"OXUILogo",@"OXUIBlock0",@"OXUIBlock1",@"OXUIBlock2",@"OXUIBlock3",@"OXUIPreset0",@"OXUIPreset1",@"OXUIPreset2",@"OXUIPreset3",@"OXUIWorld"]) containsObject:asset]) return @{};
        UIImage *image=OXLoadArt(asset,[d[@"small"] boolValue] ? 320 : 1080);
        return image ? @{@"image":image} : @{};
    }
    if ([action isEqual:@"direct"]) {
        if ([nav oxIsBusy] || ![nav oxReady]) return @{@"error":OXText(@"Wait for the launcher to finish.")};
        if (!OXEndpoint(d[@"address"])) return @{@"error":OXText(@"Enter a hostname, IPv4 or [IPv6] with an optional port from 1 to 65535.")};
        if (!OXQuickPlayVersion(PLProfiles.current.selectedProfile[@"lastVersionId"]))
            return @{@"error":OXText(@"Choose a Minecraft 1.20–1.21.x release or a matching Fabric instance.")};
        if (!BaseAuthenticator.current) return @{@"error":OXText(@"Choose a player first.")};
        [nav oxLaunchServer:d[@"address"]];
        return [self status];
    }
    if ([action isEqual:@"launch"]) {
        if ([d[@"stop"] boolValue]) { [nav oxCancelDownload];return [self status]; }
        if (![nav oxIsBusy] && ![nav oxReady]) return @{@"error":OXText(@"Please wait for the version list.")};
        if (!BaseAuthenticator.current) OXChoose(self);
        else [nav performInstallOrShowDetails:self.host.view];
        return [self status];
    }
    if ([nav oxIsBusy]) return @{@"error":OXText(@"Wait for the current download.")};
    if ([action isEqual:@"touch"]) {
        if (d[@"hide"]) setPrefBool(@"control.hardware_hide",[d[@"hide"] boolValue]);
        if (d[@"speed"]) setPrefFloat(@"control.mouse_speed",MAX(10,MIN(200,[d[@"speed"] floatValue])));
        if (d[@"haptic"]) setPrefBool(@"control.disable_haptics",![d[@"haptic"] boolValue]);
        return @{@"hide":@(getPrefBool(@"control.hardware_hide")),@"speed":@(getPrefFloat(@"control.mouse_speed")),@"haptic":@(!getPrefBool(@"control.disable_haptics"))};
    }
    if ([action isEqual:@"logout"]) {
        setPrefObject(@"internal.selected_account", @"");
        BaseAuthenticator.current=nil;
        return [self snapshot];
    }
    if ([action isEqual:@"player"]) OXChoose(self);
    else if ([action isEqual:@"versions"]) OXPush(self,[OXCatalog new]);
    else if ([action isEqual:@"instances"]) {
        if (d[@"root"] && getenv("GAME_DIR")) return @{@"path":@(getenv("GAME_DIR")).stringByResolvingSymlinksInPath};
        if (d[@"adopt"]) {
            NSString *failure=[[OXInstances new] adopt:d[@"adopt"] version:d[@"version"]];
            if (failure) return @{@"error":failure};
            [nav reloadProfileList];
            return [self snapshot];
        }
        if (d[@"installer"]) {
            NSString *path=d[@"installer"];
            if (![path.lastPathComponent isEqual:@"installer.jar"] || ![path isEqual:path.stringByResolvingSymlinksInPath] ||
                ![path hasPrefix:[NSTemporaryDirectory().stringByResolvingSymlinksInPath stringByAppendingString:@"/"]]) return @{@"error":OXText(@"Invalid profile")};
            [nav enterModInstallerWithPath:path hitEnterAfterWindowShown:NO];
        } else OXPush(self,[OXInstances new]);
    }
    else if ([action isEqual:@"advanced"]) {
        if ([d[@"preferences"] boolValue]) {
            NSDictionary *result=OXPreferences(d);
            if (d[@"key"]) [self refresh];
            return result;
        }
        [self.shell show:@"Settings"];
    }
    else if ([action isEqual:@"inputSettings"]) [self.shell show:@"InputOptions"];
    else if ([action isEqual:@"performance"]) [self.shell show:@"PerformanceOptions"];
    else if ([action isEqual:@"catalog"]) {
        [self.shell show:[d[@"optimize"] boolValue] ? @"Optimize" : @"Catalog"];
    }
    else if ([action isEqual:@"diagnostics"]) OXShareDiagnostics(self,self.host.view);
    else if ([action isEqual:@"select"]) {
        NSString *failure=[[OXInstances new] activate:d[@"name"]];
        if (failure) return @{@"error":failure};
        if ([nav respondsToSelector:@selector(reloadProfileList)]) [nav reloadProfileList];
        return [self snapshot];
    } else if ([action isEqual:@"layout"]) {
        if (d[@"choices"] && getenv("AME_HOME")) {
            NSString *dir=[@(getenv("AME_HOME")).stringByResolvingSymlinksInPath stringByAppendingPathComponent:@"controlmap"];
            return @{@"path":dir,@"active":[PLProfiles resolveKeyForCurrentProfile:@"defaultTouchCtrl"] ?: @""};
        }
        return OXReadPads([d[@"reset"] boolValue]);
    }
    else if ([action isEqual:@"list"]) return OXManageFiles(d,NO);
    else if ([action isEqual:@"hud"]) OXSet(@"ox.hud",[d[@"value"] boolValue]);
    else if ([action isEqual:@"logs"]) setPrefBool(@"general.debug_logging",[d[@"value"] boolValue]);
    else if ([action isEqual:@"auto"]) setPrefBool(@"java.auto_ram",[d[@"value"] boolValue]);
    else if ([action isEqual:@"ram"]) {
        setPrefFloat(@"java.allocated_memory",MAX(512,MIN([self limit],[d[@"value"] intValue])));
        setPrefBool(@"java.auto_ram",NO);
    } else if ([action isEqual:@"preset"]) {
        NSUInteger i=[@[@"Quick",@"Classic",@"Large"] indexOfObject:d[@"value"]];
        if (i>2) return @{@"error":OXText(@"Unknown preset")};
        setPrefFloat(@"control.button_scale", [(@[@80,@100,@125])[i] floatValue]);
        setPrefFloat(@"control.mouse_speed", [(@[@65,@100,@85])[i] floatValue]);
        setPrefFloat(@"control.press_duration", [(@[@240,@400,@450])[i] floatValue]);
    } else {
        if (![PLProfiles.current.selectedProfileName isEqual:d[@"name"]]) return @{@"error":OXText(@"Active instance changed.")};
        if ([action isEqual:@"toggle"]) return OXManageFiles(d,YES);
        NSString *failure=nil;
        if ([action isEqual:@"save"] && d[@"binding"]) {
            NSString *file=d[@"binding"];
            if (![file isKindOfClass:NSString.class] || ![file hasPrefix:@"OX-"] || ![file hasSuffix:@".json"] ||
                file.length!=44 || ![[NSUUID alloc] initWithUUIDString:[file substringWithRange:NSMakeRange(3,36)]])
                return @{@"error":OXText(@"Invalid layout")};
            NSMutableDictionary *item=[PLProfiles.current.selectedProfile mutableCopy];
            item[@"defaultTouchCtrl"]=file;
            failure=OXCommitProfile(item);
        } else if ([action isEqual:@"save"]) failure=OXWritePads(d[@"pads"]);
        else if ([action isEqual:@"settings"]) {
            NSMutableDictionary *item=[PLProfiles.current.selectedProfile mutableCopy];
            if (![(@[@"0",@"8",@"17",@"21",@"25"]) containsObject:d[@"java"]] || ![self snapshot][@"renderers"][d[@"renderer"]])
                return @{@"error":OXText(@"Unsupported runtime or renderer")};
            if ([d[@"args"] length]>1024 || [d[@"args"] containsString:@"\n"]) return @{@"error":OXText(@"Use one line of up to 1024 characters.")};
            item[@"javaVersion"]=d[@"java"]; item[@"javaArgs"]=d[@"args"]; item[@"renderer"]=d[@"renderer"];
            failure=OXCommitProfile(item);
        } else return @{@"error":OXText(@"Unknown action")};
        if (failure) return @{@"error":failure};
        return [self snapshot];
    }
    return @{};
}
@end

@implementation OXSettingsRoute
- (void)viewDidLoad { [super viewDidLoad]; [self.shell show:@"Settings"]; }
- (NSString *)imageName { return @"MenuSettings"; }
@end
