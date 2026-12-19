// Simulator-only host. Exercise production screens and profile files without a JVM or a signing identity.
#import "LauncherNewsViewController.m"
#import "OXOverlay.m"
double OXReadWaitMS(unsigned *calls) { *calls=0; return 0; }
#import "OXDiagnostic.h"
#import "authenticator/BaseAuthenticator.m"
#import "authenticator/LocalAuthenticator.m"
#import "LauncherPreferencesViewController.h"
#undef NSLog
#define REQUIRE(x) do { if (!(x)) { NSString *msg = [NSString stringWithFormat:@"Smoke failed at %d", __LINE__]; [msg writeToFile:[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/failure.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil]; fprintf(stderr, "%s\n", msg.UTF8String); abort(); } } while(0)

// Isolate platform services and the screens outside the test route.
@implementation LauncherNavigationController
- (BOOL)oxIsBusy { return NO; }
- (BOOL)oxReady { return YES; }
@end
@implementation PLPrefTableViewController
@end
@implementation LauncherPreferencesViewController
@end
@implementation LauncherProfilesViewController
@end
@implementation MicrosoftAuthenticator
@end
NSArray *getRendererKeys(BOOL def) { return @[@"auto"]; }
NSArray *getRendererNames(BOOL def) { return @[@"Auto"]; }
@interface OXSettings (SmokeAccess)
@property(readonly) UITableView *table;
@property(readonly) UIStackView *rail;
@property(readonly) NSArray *pages;
@end
BOOL isJITEnabled(BOOL check) { return NO; }
NSString *localize(NSString *key, NSString *comment) {
    return [NSBundle.mainBundle localizedStringForKey:key value:key table:@"Localizable"];
}
void showDialog(NSString *title, NSString *message) { abort(); }
id getPrefObject(NSString *key) { return [NSUserDefaults.standardUserDefaults objectForKey:key]; }
BOOL getPrefBool(NSString *key) { return [getPrefObject(key) boolValue]; }
float getPrefFloat(NSString *key) { return [getPrefObject(key) floatValue]; }
void setPrefObject(NSString *key, id value) { [NSUserDefaults.standardUserDefaults setObject:value forKey:key]; }
void setPrefBool(NSString *key, BOOL value) { setPrefObject(key,@(value)); }
void setPrefFloat(NSString *key, float value) { setPrefObject(key,@(value)); }
NSMutableDictionary *parseJSONFromFile(NSString *file) {
    NSError *error = nil;
    NSData *bytes = [NSData dataWithContentsOfFile:file options:0 error:&error];
    id data = bytes ? [NSJSONSerialization JSONObjectWithData:bytes options:NSJSONReadingMutableContainers error:&error] : nil;
    return data ?: [@{@"NSErrorObject":error} mutableCopy];
}
NSError *saveJSONToFile(NSDictionary *value, NSString *path) {
    NSError *err = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:value options:0 error:&err];
    [data writeToFile:path options:NSDataWritingAtomic error:&err];
    return err;
}
// Auto Layout rounds gradient edges to the nearest physical pixel.
// The landscape dashboard uses fractional widths in points.
static BOOL OXAligned(CGRect a, CGRect b) {
    const CGFloat pixel = 1.0 / UIScreen.mainScreen.scale + .001;
    return !CGRectIsEmpty(a) && !CGRectIsEmpty(b) &&
        fabs(CGRectGetMinX(a)-CGRectGetMinX(b)) <= pixel && fabs(CGRectGetMaxX(a)-CGRectGetMaxX(b)) <= pixel &&
        fabs(CGRectGetMinY(a)-CGRectGetMinY(b)) <= pixel && fabs(CGRectGetMaxY(a)-CGRectGetMaxY(b)) <= pixel;
}
@interface Smoke : UIResponder<UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
static NSString *output(void) { return [NSHomeDirectory() stringByAppendingPathComponent:@"Documents"]; }
@implementation Smoke
- (void)capturePages:(NSArray *)pages home:(LauncherNewsViewController *)home index:(NSUInteger)i finished:(dispatch_block_t)done {
    if (i == pages.count) { done(); return; }
    NSString *page=pages[i];
    if ([page hasPrefix:@"inspect:"]) {
        [NSNotificationCenter.defaultCenter postNotificationName:@"OXInspect" object:[page substringFromIndex:8]];
    } else if ([page hasPrefix:@"skin:"]) {
        [NSNotificationCenter.defaultCenter postNotificationName:@"OXSkinPreview" object:[page substringFromIndex:5]];
    } else if ([page isEqual:@"profile"]) OXNew(home);
    else if ([page isEqual:@"dismiss"]) [home dismissViewControllerAnimated:NO completion:nil];
    else if ([page isEqual:@"uk"]) {
        [NSUserDefaults.standardUserDefaults setObject:@"uk" forKey:@"ox.ui.language"];
        REQUIRE([OXText(@"Settings") isEqual:@"Налаштування"]);
    } else if ([page isEqual:@"system"]) [NSUserDefaults.standardUserDefaults removeObjectForKey:@"ox.ui.language"];
    else [home.shell show:page];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(i == 3 || i>=11 ? 1400 : 850)*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        [self capture:[NSString stringWithFormat:@"Swift%lu.png",(unsigned long)i]];
        [self capturePages:pages home:home index:i+1 finished:done];
    });
}
- (void)capture:(NSString *)file {
    [self.window layoutIfNeeded];
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithBounds:self.window.bounds];
    NSData *png = [r PNGDataWithActions:^(UIGraphicsImageRendererContext *ctx){
        [self.window drawViewHierarchyInRect:self.window.bounds afterScreenUpdates:YES];
    }];
    REQUIRE([png writeToFile:[output() stringByAppendingPathComponent:file] atomically:YES]);
}
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    if ([NSFileManager.defaultManager fileExistsAtPath:[output() stringByAppendingPathComponent:@"failure.txt"]]) {
        fprintf(stderr,"%s\\n", [NSString stringWithContentsOfFile:[output() stringByAppendingPathComponent:@"failure.txt"] encoding:NSUTF8StringEncoding error:nil].UTF8String);
        return NO;
    }
    setenv("AME_HOME", output().fileSystemRepresentation, 1);
    setenv("GAME_DIR", output().fileSystemRepresentation, 1);
    setPrefFloat(@"video.resolution",100);
    setPrefFloat(@"control.button_scale",100);
    setPrefFloat(@"control.mouse_speed",100);
    setPrefFloat(@"control.press_duration",400);
    setPrefBool(@"control.gesture_hotbar",YES);
    LauncherNewsViewController *home = [LauncherNewsViewController new];
    LauncherNavigationController *nav = [[LauncherNavigationController alloc] initWithRootViewController:home];
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.window.rootViewController = nav;
    [self.window makeKeyAndVisible];
    [UIView setAnimationsEnabled:NO];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
        REQUIRE([UIFont fontWithName:@"Monocraft" size:12] != nil);
        REQUIRE([UIFont fontWithName:@"Monocraft-Bold" size:18] != nil);
        NSString *lang=[NSUserDefaults.standardUserDefaults stringForKey:@"OXExpectedLanguage"];
        if (lang) {
            NSString *expected=[lang isEqual:@"ru"] ? @"Настройки" : @"Settings";
            REQUIRE([OXText(@"Settings") isEqual:expected]);
        }
        extern int32_t OXCheckState(void);
        int32_t stateCheck = OXCheckState();
        if (stateCheck) NSLog(@"State check %d failed", stateCheck);
        REQUIRE(stateCheck == 0);
        REQUIRE(OXEndpoint(@"play.example.org") && OXEndpoint(@"127.0.0.1:25565") && OXEndpoint(@"[::1]:1"));
        REQUIRE(!OXEndpoint(@"bad host") && !OXEndpoint(@"https://example.org") && !OXEndpoint(@"host:0"));
        REQUIRE(!OXEndpoint(@"host:65536") && !OXEndpoint(@"[::1]x") && !OXEndpoint(@"--server"));
        REQUIRE(OXQuickPlayVersion(@"1.20.5") && OXQuickPlayVersion(@"fabric-loader-0.16.4-1.21.1"));
        REQUIRE(!OXQuickPlayVersion(@"1.19.4") && !OXQuickPlayVersion(@"latest-release"));
        REQUIRE(!BaseAuthenticator.current);
        OXSelect(home, @"Steve");
        REQUIRE([BaseAuthenticator.current.authData[@"profileId"] isEqual:OXOfflineID(@"Steve")]);
        OXSelect(home, @"Alex");
        REQUIRE(OXPlayers(OXDirectory()).count == 2);
        OXSelect(home, @"Steve");
        BaseAuthenticator.current = nil;
        REQUIRE([BaseAuthenticator.current.authData[@"username"] isEqual:@"Steve"]);
        REQUIRE([[home snapshot][@"user"] isEqual:@"Steve"]);
        REQUIRE([[[home snapshot][@"versions"] allValues] containsObject:@"1.20.5"]);
        REQUIRE(home.host.view.window==self.window && [UIImage imageNamed:@"OXFortress"]);
        [self capture:@"Home.png"];
        REQUIRE(![home performAction:@"hud" data:@{@"value":@YES}][@"error"]);
        OXAttachMeter(home.view);
        OXMeter *meter=(OXMeter *)home.view.subviews.lastObject;
        [meter layoutIfNeeded];
        REQUIRE(meter.badge.bounds.size.height==17);
        REQUIRE(!meter.badge.userInteractionEnabled);
        REQUIRE([meter hitTest:meter.badge.center withEvent:nil]==nil);
        if (NSProcessInfo.processInfo.thermalState<2) REQUIRE(meter.badge.bounds.size.width<=72);
        REQUIRE([meter hitTest:CGPointMake(2,2) withEvent:nil]==nil);
        meter.note=[UILabel new];
        [meter gamePosition:[NSNotification notificationWithName:@"OXGamePosition" object:@"/execute in minecraft:overworld run tp @s -3.2 65.0 7.2 0 0"]];
        REQUIRE([meter.note.text isEqual:@"-4  65  7  S"]);
        [meter gamePosition:[NSNotification notificationWithName:@"OXGamePosition" object:@"/execute in minecraft:overworld run tp @s -3.2 65.0 7.2 -90 0"]];
        REQUIRE([meter.note.text isEqual:@"-4  65  7  E"]);
        [meter gamePosition:[NSNotification notificationWithName:@"OXGamePosition" object:@"/execute in minecraft:overworld run tp @s -3.2 65.0 7.2"]];
        REQUIRE([meter.note.text isEqual:@"-4  65  7"]);
        [self capture:@"Meter.png"];
        [meter removeFromSuperview];
        OXInstances *instances=[OXInstances new];
        NSString *initial=PLProfiles.current.selectedProfileName;
        REQUIRE(![instances createNamed:@"Survival"]);
        NSString *one=[PLProfiles resolveKeyForCurrentProfile:@"gameDir"];
        REQUIRE([instances createNamed:@"survival"]!=nil && [instances createNamed:@"../x"]!=nil);
        REQUIRE(![instances createNamed:@"Creative"]);
        [PLProfiles updateCurrent];
        REQUIRE([PLProfiles.current.selectedProfileName isEqual:@"Creative"]);
        REQUIRE(![one isEqual:[PLProfiles resolveKeyForCurrentProfile:@"gameDir"]]);
        REQUIRE([NSFileManager.defaultManager fileExistsAtPath:[[output() stringByAppendingPathComponent:one] stringByAppendingPathComponent:@"saves"]]);
        [nav pushViewController:instances animated:NO];
        [instances.tableView layoutIfNeeded];
        [self capture:@"Instances.png"];
        [instances.navigationItem.rightBarButtonItem.target performSelector:instances.navigationItem.rightBarButtonItem.action];
        [instances.view layoutIfNeeded];
        REQUIRE([instances.tableView.tableHeaderView viewWithTag:720]!=nil);
        [self capture:@"NewInstance.png"];
        [instances.view endEditing:YES];
        REQUIRE(![instances activate:initial]);
        [nav popViewControllerAnimated:NO];
        [home.view layoutIfNeeded];
        REQUIRE(OXAligned(home.host.view.frame,home.view.bounds));
        NSDictionary *layout=OXReadPads(YES);
        NSMutableArray *custom=[NSJSONSerialization JSONObjectWithData:layout[@"pads"] options:NSJSONReadingMutableContainers error:nil];
        [custom[0] addEntriesFromDictionary:@{@"shape":@"rectangle",@"height":@74,@"angle":@35,@"codes":@[@87,@32],@"sequence":@YES}];
        NSData *customData=[NSJSONSerialization dataWithJSONObject:custom options:0 error:nil];
        REQUIRE(!OXWritePads(customData));
        NSString *file=[PLProfiles resolveKeyForCurrentProfile:@"defaultTouchCtrl"];
        NSDictionary *doc=parseJSONFromFile([[output() stringByAppendingPathComponent:@"controlmap"] stringByAppendingPathComponent:file]);
        NSDictionary *button=doc[@"mControlDataList"][0];
        REQUIRE([button[@"height"] intValue]==74 && [button[@"oxAngle"] intValue]==35);
        REQUIRE([button[@"oxSequence"] count]==2 && [button[@"keycodes"][0] intValue]==0);
        custom[0][@"angle"]=@999;
        NSData *malformed=[NSJSONSerialization dataWithJSONObject:custom options:0 error:nil];
        REQUIRE(OXWritePads(malformed)!=nil);
        REQUIRE([[PLProfiles resolveKeyForCurrentProfile:@"defaultTouchCtrl"] isEqual:file]);
        REQUIRE(![home performAction:@"save" data:(@{@"name":initial,@"pads":layout[@"pads"]})][@"error"]);
        REQUIRE([home performAction:@"toggle" data:@{@"name":@"invalid"}][@"error"]);
        NSDictionary *config=@{@"name":initial,@"args":@"-Dox.test=true",@"java":@"21",@"renderer":@"auto"};
        REQUIRE(![home performAction:@"settings" data:config][@"error"]);
        [PLProfiles updateCurrent];
        REQUIRE([[PLProfiles resolveKeyForCurrentProfile:@"javaArgs"] isEqual:@"-Dox.test=true"]);
        REQUIRE([[PLProfiles resolveKeyForCurrentProfile:@"javaVersion"] isEqual:@"21"]);
        for (NSString *kind in @[@"mods",@"resourcepacks"]) {
            NSString *file=[kind isEqual:@"mods"] ? @"check.jar" : @"check.zip";
            NSString *dir=[output() stringByAppendingPathComponent:kind];
            REQUIRE([NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil]);
            NSString *path=[dir stringByAppendingPathComponent:file];
            REQUIRE([@"test" writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]);
            NSMutableDictionary *request=[@{@"file":file,@"name":initial,@"kind":kind,@"enabled":@NO} mutableCopy];
            REQUIRE(![home performAction:@"toggle" data:request][@"error"]);
            REQUIRE([NSFileManager.defaultManager fileExistsAtPath:[path stringByAppendingString:@".disabled"]]);
            REQUIRE([OXManageFiles(request,NO)[@"files"][file] isEqual:@NO]);
            request[@"enabled"]=@YES;
            REQUIRE(![home performAction:@"toggle" data:request][@"error"]);
            REQUIRE([NSFileManager.defaultManager fileExistsAtPath:path]);
        }
        NSString *backups=[output() stringByAppendingPathComponent:@"ObsidianX-Backups"];
        NSArray *sets=[NSFileManager.defaultManager contentsOfDirectoryAtPath:backups error:nil];
        REQUIRE(sets.count==2);
        for (NSString *folder in sets) {
            NSString *snapshot=[backups stringByAppendingPathComponent:folder];
            REQUIRE([NSFileManager.defaultManager fileExistsAtPath:[snapshot stringByAppendingPathComponent:@"config"]]);
            REQUIRE([NSFileManager.defaultManager fileExistsAtPath:[snapshot stringByAppendingPathComponent:@"mods"]]);
        }
        for (NSString *name in @[@"OXUILogo",@"OXUIBlock0",@"OXUIBlock1",@"OXUIBlock2",@"OXUIBlock3",@"OXUIPreset0",@"OXUIPreset1",@"OXUIPreset2",@"OXUIPreset3",@"OXUIWorld"]) {
            NSDictionary *art=[home performAction:@"art" data:@{@"asset":name,@"small":@YES}];
            REQUIRE([art[@"image"] isKindOfClass:UIImage.class]);
        }
        for (NSString *world in @[@"Survival World #1",@"Creative Test",@"Hardcore Run"]) {
            NSString *folder=[[output() stringByAppendingPathComponent:@"saves"] stringByAppendingPathComponent:world];
            REQUIRE([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil]);
            extern int32_t OXCreateLevelFixture(const char *,uint8_t);
            REQUIRE(OXCreateLevelFixture([folder stringByAppendingPathComponent:@"level.dat"].fileSystemRepresentation, [world hasPrefix:@"Creative"] ? 1 : 0)==0);
            REQUIRE([NSFileManager.defaultManager copyItemAtPath:[NSBundle.mainBundle pathForResource:@"OXUIBlock1" ofType:@"png"] toPath:[folder stringByAppendingPathComponent:@"icon.png"] error:nil]);
        }
        NSArray *pages=@[@"Instances & Versions",@"Mods & Packs",@"Controls & Layout",@"Saves & Worlds",@"Custom Theme",@"Settings",@"Play",@"Studio",@"Play",@"Workshop",@"Play",@"Studio",@"inspect:keys",@"inspect:chat",@"inspect:focus",@"inspect:close",@"Play",@"skin:open",@"skin:close",@"profile",@"dismiss",@"Settings",@"uk",@"system",@"Play"];
        [self capturePages:pages home:home index:0 finished:^{
        [home performAction:@"advanced" data:@{}];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
            REQUIRE([nav.topViewController isKindOfClass:OXSettings.class]);
            OXSettings *settings = (id)nav.topViewController;
            [self capture:@"Settings.png"];
            REQUIRE(home.view.bounds.size.width > home.view.bounds.size.height);
            for (NSNumber *page in @[@0,@2,@3]) {
                [(UIButton *)settings.rail.arrangedSubviews[page.integerValue] sendActionsForControlEvents:UIControlEventTouchUpInside];
                [settings.table layoutIfNeeded];
                if (page.integerValue == 2) { [self capture:@"Controls.png"]; continue; }
                NSArray *rows=settings.pages[page.integerValue][2];
                NSString *key=page.integerValue ? @"ox.compact" : @"ox.cacheOnly";
                NSUInteger row=[rows indexOfObjectPassingTest:^BOOL(NSArray *entry,NSUInteger index,BOOL *stop){ return [entry.firstObject isEqual:key]; }];
                REQUIRE(row != NSNotFound);
                NSIndexPath *idx = [NSIndexPath indexPathForRow:row inSection:0];
                [settings.table scrollToRowAtIndexPath:idx atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
                [settings.table layoutIfNeeded];
                UITableViewCell *cell = [settings.table cellForRowAtIndexPath:idx];
                UISwitch *toggle = (id)cell.accessoryView;
                REQUIRE([toggle isKindOfClass:UISwitch.class]);
                toggle.on = YES;
                [toggle sendActionsForControlEvents:UIControlEventValueChanged];
            }
            REQUIRE(getPrefBool(@"ox.cacheOnly") && getPrefBool(@"ox.compact"));
            [nav popViewControllerAnimated:NO];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
                REQUIRE([[home status][@"status"] containsString:[NSBundle.mainBundle localizedStringForKey:@" · Cache only" value:nil table:@"OXPlay"]]);
                [self capture:@"Compact.png"];
                [home performAction:@"versions" data:@{}];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
                OXCatalog *library=(id)nav.topViewController;
                REQUIRE([library isKindOfClass:OXCatalog.class]);
                [library.view layoutIfNeeded];
                REQUIRE(library.tableView.backgroundView==nil);
                [self capture:@"Library.png"];
                [nav popToRootViewControllerAnimated:NO];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
                OXPush(home,[OXStudio new]);
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
                OXStudio *studio=(id)nav.topViewController;
                REQUIRE([studio isKindOfClass:OXStudio.class]);
                [studio.view layoutIfNeeded];
                [self capture:@"Studio.png"];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
                [studio focusCanvas]; [studio.view layoutIfNeeded]; [self capture:@"Canvas.png"];
                [studio focusCanvas];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
                setPrefFloat(@"control.button_scale",150);
                [studio saveLayout];
                [PLProfiles updateCurrent];
                NSString *saved = PLProfiles.current.selectedProfile[@"defaultTouchCtrl"];
                REQUIRE([saved hasPrefix:@"OX-"]);
                NSDictionary *record = parseJSONFromFile([[output() stringByAppendingPathComponent:@"controlmap"] stringByAppendingPathComponent:saved]);
                REQUIRE([record[@"version"] intValue]==8 && [record[@"mControlDataList"] count]==15);
                REQUIRE([record[@"mControlDataList"][6][@"keycodes"][0] intValue]==32);
                REQUIRE([record[@"scaledAt"] intValue]==100);
                REQUIRE([record[@"mControlDataList"][6][@"width"] intValue]*150/[record[@"scaledAt"] intValue]==120);
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
                [home performAction:@"advanced" data:@{}];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
                OXSettings *diag = (id)nav.topViewController;
                [diag.view layoutIfNeeded];
                NSIndexPath *row = [NSIndexPath indexPathForRow:3 inSection:0];
                [diag.table scrollToRowAtIndexPath:row atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
                [diag.table layoutIfNeeded];
                REQUIRE([[diag.table cellForRowAtIndexPath:row].accessibilityIdentifier isEqual:@"ox.diagnostics"]);
                [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"ox.streamer"];
                NSString *raw = @"java.lang.NoClassDefFoundError: PrivateName --accessToken Secret Steve 192.0.2.2 [2001:db8::1] mc.example.org /var/mobile/Private";
                REQUIRE([raw writeToFile:[output() stringByAppendingPathComponent:@"latestlog.old.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil]);
                OXRecordLaunch(output(),@"1.20.5",@"java-21-openjdk",1024,1920,1080);
                OXSample(@"1,60,120,1,0,40,150.0,0,10,2,3,1,4,100,0,0,17\n",YES);
                [diag.table.delegate tableView:diag.table didSelectRowAtIndexPath:row];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),dispatch_get_main_queue(),^{
                    UINavigationController *modal = (id)(diag.presentedViewController ?: nav.presentedViewController);
                    REQUIRE([modal isKindOfClass:UINavigationController.class]);
                    UITextView *report = (id)modal.topViewController.view;
                    REQUIRE([report isKindOfClass:UITextView.class]);
                    REQUIRE([report.text containsString:@"NoClassDefFoundError"] && [report.text containsString:@"150.0,0"]);
                    REQUIRE(![report.text containsString:@"Secret"] && ![report.text containsString:@"PrivateName"]);
                    for (NSString *secret in @[@"Steve",@"192.0.2.2",@"2001:db8",@"mc.example.org",@"/var/mobile/"]) {
                        REQUIRE(![report.text containsString:secret]);
                    }
                    REQUIRE([report.text containsString:OXBuildLabel()]);
                    [self capture:@"Diagnostics.png"];
                    [@"ok" writeToFile:[output() stringByAppendingPathComponent:@"done"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
                });
                });
                });
                });
                });
                });
                });
                });
            });
        });
        }];
    });
    return YES;
}
@end
int main(int argc,char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(Smoke.class)); }
}
