// Simulator-only host. Exercise production screens and profile files without a JVM or a signing identity.
#import "LauncherNewsViewController.m"
#import "authenticator/BaseAuthenticator.m"
#import "authenticator/LocalAuthenticator.m"
#import "LauncherPreferencesViewController.h"
#undef NSLog
#define REQUIRE(x) do { if (!(x)) { fprintf(stderr, "Smoke failed at %d\n", __LINE__); abort(); } } while(0)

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
@interface Smoke : UIResponder<UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
static NSString *output(void) { return [NSHomeDirectory() stringByAppendingPathComponent:@"Documents"]; }
@implementation Smoke
- (void)capture:(NSString *)file {
    [self.window layoutIfNeeded];
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithBounds:self.window.bounds];
    NSData *png = [r PNGDataWithActions:^(UIGraphicsImageRendererContext *ctx){
        [self.window drawViewHierarchyInRect:self.window.bounds afterScreenUpdates:YES];
    }];
    REQUIRE([png writeToFile:[output() stringByAppendingPathComponent:file] atomically:YES]);
}
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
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
        REQUIRE(!BaseAuthenticator.current);
        OXSelect(home, @"Steve");
        REQUIRE([BaseAuthenticator.current.authData[@"profileId"] isEqual:OXOfflineID(@"Steve")]);
        OXSelect(home, @"Alex");
        REQUIRE(OXPlayers(OXDirectory()).count == 2);
        OXSelect(home, @"Steve");
        BaseAuthenticator.current = nil;
        REQUIRE([BaseAuthenticator.current.authData[@"username"] isEqual:@"Steve"]);
        REQUIRE([home.player.currentTitle containsString:@"Steve"]);
        REQUIRE([home.version.currentTitle containsString:@"1.20.5"]);
        [self capture:@"Home.png"];
        REQUIRE(CGRectEqualToRect(home.glow.frame,home.play.bounds));
        REQUIRE(CGRectEqualToRect(home.shade.frame,home.hero.bounds));
        [home.optionsButton sendActionsForControlEvents:UIControlEventTouchUpInside];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
            REQUIRE([nav.topViewController isKindOfClass:OXSettings.class]);
            OXSettings *settings = (id)nav.topViewController;
            [self capture:@"Settings.png"];
            REQUIRE(home.view.bounds.size.width > home.view.bounds.size.height);
            for (NSNumber *page in @[@0,@2,@3]) {
                [(UIButton *)settings.rail.arrangedSubviews[page.integerValue] sendActionsForControlEvents:UIControlEventTouchUpInside];
                [settings.table layoutIfNeeded];
                if (page.integerValue == 2) { [self capture:@"Controls.png"]; continue; }
                NSIndexPath *idx = [NSIndexPath indexPathForRow:page.integerValue ? 3 : 1 inSection:0];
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
                REQUIRE(home.heroWidth.multiplier < .4);
                REQUIRE([home.caption.text containsString:@"КЭШ"]);
                [self capture:@"Compact.png"];
                REQUIRE(CGRectEqualToRect(home.glow.frame,home.play.bounds));
                REQUIRE(CGRectEqualToRect(home.shade.frame,home.hero.bounds));
                [@"ok" writeToFile:[output() stringByAppendingPathComponent:@"done"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
            });
        });
    });
    return YES;
}
@end
int main(int argc,char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(Smoke.class)); }
}
