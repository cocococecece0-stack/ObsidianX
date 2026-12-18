// ObsidianX Play • GPL-3.0
#import "LauncherNewsViewController.h"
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
- (void)performInstallOrShowDetails:(id)sender;
- (void)reloadProfileList;
- (BOOL)oxIsBusy;
- (BOOL)oxReady;
@end

static void OXMessage(UIViewController *vc, NSString *text) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Профиль" message:text preferredStyle:UIAlertControllerStyleAlert];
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
            OXMessage(vc, @"Этот ник уже сохранён с другим регистром. Выберите его из списка.");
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
            OXMessage(vc, @"Файл занят или повреждён. Данные сохранены, выберите другой ник.");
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
        OXMessage(vc, @"Подождите окончания загрузки.");
        return;
    }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Локальный игрок"
        message:@"Введите новый или сохранённый ник. От 3 до 16 латинских букв, цифр или знаков _."
        preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"Ник";
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.keyboardType = UIKeyboardTypeASCIICapable;
        field.accessibilityIdentifier = @"ox.nickname";
    }];
    __weak UIAlertController *weakAlert = a;
    [a addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Выбрать" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *name = weakAlert.textFields.firstObject.text;
        name = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (OXValidName(name)) OXSelect(vc, name);
            else OXMessage(vc, @"Ник должен содержать от 3 до 16 латинских букв, цифр или знаков _.");
        });
    }]];
    [vc presentViewController:a animated:YES completion:nil];
}

void OXChoose(UIViewController *vc) {
    if ([vc.navigationController isKindOfClass:LauncherNavigationController.class] &&
        [(LauncherNavigationController *)vc.navigationController oxIsBusy]) {
        OXMessage(vc, @"Подождите окончания загрузки."); return;
    }
    NSArray *names = OXPlayers(OXDirectory());
    if (!names.count) { OXNew(vc); return; }
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Локальные профили"
        message:@"Миры хранятся в папке инстанса. Ник определяет UUID игрока." preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSString *name in names) {
        NSString *title = [name isEqual:BaseAuthenticator.current.authData[@"username"]] ?
            [@"✓  " stringByAppendingString:name] : name;
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
            OXSelect(vc, name);
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Создать профиль" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
        dispatch_async(dispatch_get_main_queue(), ^{ OXNew(vc); });
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = vc.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(vc.view.bounds),CGRectGetMidY(vc.view.bounds),1,1);
    [vc presentViewController:sheet animated:YES completion:nil];
}

#import "OXPolicy.h"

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
    NSString *version=[PLProfiles.current.selectedProfile[@"lastVersionId"] componentsSeparatedByString:@"-"].lastObject;
    NSInteger java=MAX(OXJavaForVersion(version),[PLProfiles.current.selectedProfile[@"javaVersion"] integerValue]);
    NSString *text=[NSString stringWithFormat:@"Java %ld · %@ · %@",(long)java,isJITEnabled(false)?@"JIT active":@"JIT required",
        OXInt(@"ox.cacheOnly",0)?@"КЭШ":OXHeat(NSProcessInfo.processInfo.thermalState)];
    if (OXInt(@"ox.hideStats",0)) text=isJITEnabled(false) ? @"JIT active" : @"JIT required";
    if (!ready) text=@"Checking versions…";
    if (busy) text=[NSString stringWithFormat:@"Downloading %.0f%%",nav.progressViewMain.progress*100];
    return @{@"busy":@(busy),@"ready":@(ready),@"status":text};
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
    if ([action isEqual:@"art"]) {
        NSString *asset=d[@"asset"];
        if (![(@[@"OXShard",@"OXSunset",@"OXLandscape",@"OXMountains",@"OXEclipse",@"OXFortress"]) containsObject:asset]) return @{};
        UIImage *image=OXLoadArt(asset,[d[@"small"] boolValue] ? 320 : 1080);
        return image ? @{@"image":image} : @{};
    }
    if ([action isEqual:@"launch"]) {
        if (![nav oxIsBusy] && ![nav oxReady]) return @{@"error":@"Please wait for the version list."};
        if (!BaseAuthenticator.current) OXChoose(self);
        else [nav performInstallOrShowDetails:self.host.view];
        return [self status];
    }
    if ([nav oxIsBusy]) return @{@"error":@"Wait for the current download."};
    if ([action isEqual:@"player"]) OXChoose(self);
    else if ([action isEqual:@"versions"]) OXPush(self,[OXCatalog new]);
    else if ([action isEqual:@"instances"]) OXPush(self,[OXInstances new]);
    else if ([action isEqual:@"advanced"]) OXPush(self,[OXSettings new]);
    else if ([action isEqual:@"performance"]) OXPush(self,[[OXSettings alloc] initWithPage:1]);
    else if ([action isEqual:@"catalog"]) OXPush(self,[OXMods new]);
    else if ([action isEqual:@"diagnostics"]) OXShareDiagnostics(self,self.host.view);
    else if ([action isEqual:@"select"]) {
        NSString *failure=[[OXInstances new] activate:d[@"name"]];
        if (failure) return @{@"error":failure};
        if ([nav respondsToSelector:@selector(reloadProfileList)]) [nav reloadProfileList];
        return [self snapshot];
    } else if ([action isEqual:@"layout"]) return OXReadPads([d[@"reset"] boolValue]);
    else if ([action isEqual:@"list"]) return OXManageFiles(d,NO);
    else if ([action isEqual:@"hud"]) OXSet(@"ox.hud",[d[@"value"] boolValue]);
    else if ([action isEqual:@"logs"]) setPrefBool(@"general.debug_logging",[d[@"value"] boolValue]);
    else if ([action isEqual:@"auto"]) setPrefBool(@"java.auto_ram",[d[@"value"] boolValue]);
    else if ([action isEqual:@"ram"]) {
        setPrefFloat(@"java.allocated_memory",MAX(512,MIN([self limit],[d[@"value"] intValue])));
        setPrefBool(@"java.auto_ram",NO);
    } else if ([action isEqual:@"preset"]) {
        NSUInteger i=[@[@"Quick",@"Classic",@"Large"] indexOfObject:d[@"value"]];
        if (i>2) return @{@"error":@"Unknown preset"};
        setPrefFloat(@"control.button_scale", [(@[@80,@100,@125])[i] floatValue]);
        setPrefFloat(@"control.mouse_speed", [(@[@65,@100,@85])[i] floatValue]);
        setPrefFloat(@"control.press_duration", [(@[@240,@400,@450])[i] floatValue]);
    } else {
        if (![PLProfiles.current.selectedProfileName isEqual:d[@"name"]]) return @{@"error":@"Active instance changed."};
        if ([action isEqual:@"toggle"]) return OXManageFiles(d,YES);
        NSString *failure=nil;
        if ([action isEqual:@"save"]) failure=OXWritePads(d[@"pads"]);
        else if ([action isEqual:@"settings"]) {
            NSMutableDictionary *item=[PLProfiles.current.selectedProfile mutableCopy];
            if (![(@[@"0",@"8",@"17",@"21",@"25"]) containsObject:d[@"java"]] || ![self snapshot][@"renderers"][d[@"renderer"]])
                return @{@"error":@"Unsupported runtime or renderer"};
            if ([d[@"args"] length]>1024 || [d[@"args"] containsString:@"\n"]) return @{@"error":@"Use one line of up to 1024 characters."};
            item[@"javaVersion"]=d[@"java"]; item[@"javaArgs"]=d[@"args"]; item[@"renderer"]=d[@"renderer"];
            failure=OXCommitProfile(item);
        } else return @{@"error":@"Unknown action"};
        if (failure) return @{@"error":failure};
        return [self snapshot];
    }
    return @{};
}
@end
