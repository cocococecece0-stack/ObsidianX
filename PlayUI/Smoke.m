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
        [home.optionsButton sendActionsForControlEvents:UIControlEventTouchUpInside];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
            REQUIRE([nav.topViewController isKindOfClass:OXSettings.class]);
            OXSettings *settings = (id)nav.topViewController;
            [self capture:@"Settings.png"];
            for (int section=0; section<2; section++) {
                NSIndexPath *idx = [NSIndexPath indexPathForRow:1 inSection:section];
                UITableViewCell *cell = [settings.tableView cellForRowAtIndexPath:idx];
                UISwitch *toggle = (id)cell.accessoryView;
                REQUIRE([toggle isKindOfClass:UISwitch.class]);
                toggle.on = YES;
                [toggle sendActionsForControlEvents:UIControlEventValueChanged];
            }
            REQUIRE(getPrefBool(@"ox.cacheOnly") && getPrefBool(@"ox.compact"));
            [nav popViewControllerAnimated:NO];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
                REQUIRE(home.heroHeight.constant == 108);
                REQUIRE([home.caption.text containsString:@"КЭШ"]);
                [self capture:@"Compact.png"];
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
