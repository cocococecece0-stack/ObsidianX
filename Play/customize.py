# GPL-3.0. Run by prepare.py inside the pinned engine checkout.
import json
import shutil
from pathlib import Path

def customize(edit):
    src = Path(__file__).resolve().parent
    native = Path("Natives")
    def replace_range(filename, start, end, replacement):
        path = native / filename
        code = path.read_text(encoding="utf-8")
        first = code.index(start)
        last = code.index(end, first)
        edit(str(path), code[first:last], replacement)

    def change(filename, before, after):
        edit(str(native / filename), before, after)

    assets = native / "Assets.xcassets"
    for appicon in assets.glob("AppIcon-*.appiconset"):
        for row in json.loads((appicon/"Contents.json").read_bytes())["images"]:
            if "filename" in row:
                shutil.copyfile(src/"Mark.png", appicon/row["filename"])
    shutil.copyfile(src/"Mark.png", native/"resources/OXMark.png")
    shutil.copyfile(src/"Island.png", native/"resources/OXLandscape.png")
    shutil.copyfile(src/"Landscape.png", native/"resources/OXMountains.png")
    for filename in ("OXSettings.h", "OXSettings.m", "OXLocal.h"):
        shutil.copyfile(src / filename, native / filename)
    change("CMakeLists.txt", "  LauncherNewsViewController.m", "  LauncherNewsViewController.m\n  OXSettings.m")
    change("LauncherPreferencesViewController.m", "Angel Aura Amethyst %@", "ObsidianX %@")
    replace_range("LauncherPreferencesViewController.m", '            @{@"key": @"appicon",',
                  '            @{@"key": @"hidden_sidebar",', "")
    change("LauncherPreferencesViewController.m", 'self.title = localize(@"Settings", nil);', 'self.title = @"Расширенные настройки";')
    for strings in (native / "resources").glob("*.lproj/Localizable.strings"):
        data = strings.read_bytes()
        for name in ("Angel Aura Amethyst", "AngelAura Amethyst", "Amethyst"):
            data = data.replace(name.encode(), b"ObsidianX")
        strings.write_bytes(data)

    shutil.copyfile(src/"Home.m", native/"LauncherNewsViewController.m")
    split = "LauncherSplitViewController.m"
    change(split, '#import "LauncherProfilesViewController.h"', '#import "LauncherNewsViewController.h"')
    change(split, '[[LauncherProfilesViewController alloc] init]', '[LauncherNewsViewController new]')
    change(split, 'detailVc.toolbarHidden = NO;', 'detailVc.toolbarHidden = YES;')
    menu = "LauncherMenuViewController.m"
    change(menu, '#import "LauncherPreferencesViewController.h"', '#import "OXSettings.h"')
    change(menu, 'vcClass:LauncherPreferencesViewController.class', 'vcClass:OXSettingsRoute.class')
    change(menu, 'indexPathForRow:1 inSection:0', 'indexPathForRow:0 inSection:0')
    change(menu, 'self.lastSelectedIndex = 1;', 'self.lastSelectedIndex = 0;')
    replace_range(menu, '    UIImageView *titleView =', '    self.options =', '''
    UILabel *titleView = [UILabel new];
    titleView.text = @"ObsidianX";
    titleView.font = [UIFont boldSystemFontOfSize:22];
    [titleView sizeToFit];
    self.navigationItem.titleView = titleView;
''')
    replace_range(menu, '- (void)selectAccount:', '- (void)displayProgress:', '''
- (void)selectAccount:(UIButton *)sender {
    extern void OXChoose(UIViewController *);
    OXChoose(contentNavigationController.topViewController);
}
- (void)updateAccountInfo {
    if (!self.accountButton || self.accountButton.tag == 6061) return;
    self.accountButton.tag = 6061;
    UIImage *mark = [UIImage imageNamed:@"OXMark"];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(34,34)];
    UIImage *icon = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx){
        CGRect frame = CGRectMake(0,0,34,34);
        [[UIBezierPath bezierPathWithRoundedRect:frame cornerRadius:10] addClip];
        [mark drawInRect:frame];
    }];
    [self.accountButton setImage:icon forState:UIControlStateNormal];
    self.accountButton.accessibilityLabel = @"Локальный игрок";
    [self.accountButton sizeToFit];
}
''')
    nav = "LauncherNavigationController.m"
    change(nav, '[self reloadProfileList];\n\n    self.versionTextField.inputView', '''unsetenv("DEMO_LOCK");
    setenv("GAME_DIR", [NSString stringWithFormat:@"%s/Library/Application Support/minecraft", getenv("AME_HOME")].UTF8String, 1);
    [self reloadProfileList];

    self.versionTextField.inputView''')
    replace_range(nav, '    if ([BaseAuthenticator.current isKindOfClass:MicrosoftAuthenticator.class])', '- (void)setViewControllers:', '''
    if ([BaseAuthenticator.current isKindOfClass:MicrosoftAuthenticator.class]) {
        setPrefObject(@"internal.selected_account", @"");
        BaseAuthenticator.current = nil;
    }
}
- (BOOL)oxIsBusy { return self.task != nil; }
- (void)oxCancelDownload {
    MinecraftResourceDownloadTask *task = self.task;
    if (!task.handleError || !task.progress || task.progress.cancelled || task.progress.finished) return;
    [task.progress cancel];
    [task oxStopTransfers];
    [self setInteractionEnabled:YES forDownloading:YES];
    self.task = nil;
    self.progressVC = nil;
}
- (BOOL)oxReady { return self.buttonInstall ? self.buttonInstall.enabled : self.buttonInstallItem.enabled; }

''')
    replace_range(nav, '    if (BaseAuthenticator.current == nil) {', '    [self setInteractionEnabled:NO forDownloading:YES];', '''
    if (![BaseAuthenticator.current isKindOfClass:LocalAuthenticator.class]) {
        extern void OXChoose(UIViewController *);
        OXChoose(self.topViewController);
        return;
    }
''')
    account = "authenticator/LocalAuthenticator.m"
    change("authenticator/BaseAuthenticator.h", "- (id)initWithInput:(NSString *)string;",
           "- (id)initWithData:(NSMutableDictionary *)data;\n- (id)initWithInput:(NSString *)string;")
    change(account, '#import "BaseAuthenticator.h"', '#import "BaseAuthenticator.h"\n#import "../OXLocal.h"')
    change("authenticator/BaseAuthenticator.m", '#import "BaseAuthenticator.h"', '#import "BaseAuthenticator.h"\n#import "../OXLocal.h"')
    change("authenticator/BaseAuthenticator.m", '+ (id)loadSavedName:(NSString *)name {', '''
+ (id)loadSavedName:(NSString *)name {
    if (!OXLocalRecord([NSString stringWithFormat:@"%s/accounts", getenv("AME_HOME")], name)) return nil;''')
    change(account, '@"00000000-0000-0000-0000-000000000000"', 'OXOfflineID(self.authData[@"username"])')
    change(account, '- (void)loginWithCallback:', '''
- (id)initWithData:(NSMutableDictionary *)data {
    if ((self = [super initWithData:data]) &&
        (!data[@"profileId"] || [data[@"profileId"] isEqual:@"00000000-0000-0000-0000-000000000000"]) &&
        [data[@"username"] length] && !data[@"xboxGamertag"]) {
        data[@"profileId"] = OXOfflineID(data[@"username"]);
        [self saveChanges];
    }
    return self;
}
- (void)loginWithCallback:''')

    download = "MinecraftResourceDownloadTask.m"
    change("MinecraftResourceDownloadTask.h", "- (void)finishDownloadWithErrorString:", "- (void)oxStopTransfers;\n- (void)finishDownloadWithErrorString:")
    change(download, "- (void)finishDownloadWithErrorString:", """- (void)oxStopTransfers {
    [self.manager invalidateSessionCancelingTasks:YES resetSession:NO];
}
- (void)finishDownloadWithErrorString:""")
    change(download, '#include <CommonCrypto/CommonDigest.h>', '#import "OXLocal.h"')
    change(download, '@property AFURLSessionManager* manager;', '''@property AFURLSessionManager* manager;
@property(nonatomic, strong) NSProgress *oxVerified;''')
    change(download, 'configuration.timeoutIntervalForRequest = 86400;', '''
    configuration.timeoutIntervalForRequest = 45;
    configuration.allowsCellularAccess = ![NSUserDefaults.standardUserDefaults boolForKey:@"ox.wifi"];
    configuration.HTTPMaximumConnectionsPerHost = 6;''')
    replace_range(download, '    BOOL fileExists = [NSFileManager.defaultManager fileExistsAtPath:path];',
                  '    NSString *name = altName', '''
    if (self.progress.cancelled) return nil;
    NSString *file = path.lastPathComponent;
    if (![BaseAuthenticator.current isKindOfClass:LocalAuthenticator.class]) {
        [self finishDownloadWithErrorString:@"Выберите локальный профиль."];
        return nil;
    }
    NSError *copyError = nil;
    NSNumber *installed = OXInstallCompat(NSBundle.mainBundle.bundlePath, @(getenv("GAME_DIR")), url, sha, path, &copyError);
    if (installed) {
        if (!installed.boolValue) {
            [self finishDownloadWithErrorString:[NSString stringWithFormat:@"Не удалось установить %@. %@", file,
                copyError.localizedDescription ?: @"Проверьте целостность приложения."]];
        } else if (success) success();
        return nil;
    }
    if ([NSFileManager.defaultManager fileExistsAtPath:path] && [self checkSHA:sha forFile:path altName:altName]) {
        if (success) success();
        return nil;
    }
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"ox.cacheOnly"]) {
        [self finishDownloadWithErrorString:[NSString stringWithFormat:@"Нет проверенной копии %@. Отключите «Только из кэша» для загрузки.", file]];
        return nil;
    }
    NSURL *source = url.length ? [NSURL URLWithString:url] : nil;
    if (!OXVanillaURL(source)) {
        [self finishDownloadWithErrorString:[NSString stringWithFormat:@"Недоступный источник %@ для %@. Выберите Vanilla 1.20.5.", source.host ?: @"—", file]];
        return nil;
    }

''')
    replace_range(download, '// Check if the account has permission to download', '// Check SHA of the file', '')
    change(download, '[self.progress cancel];', '''if (self.progress.cancelled) return;
    [self.progress cancel];''')
    change(download, '    showDialog(localize(@"Error", nil), error);', '''    dispatch_async(dispatch_get_main_queue(), ^{
        showDialog(@"ObsidianX", error);
    });''')
    change(download, '    if (!version) {', '''    if (!version) {
        if (![NSFileManager.defaultManager fileExistsAtPath:path]) {
            [self finishDownloadWithErrorString:[NSString stringWithFormat:@"Версия %@ не установлена. Для первого запуска подключитесь к интернету и отключите режим «Только из кэша».", versionStr]];
            return;
        }''')
    change(download, '    NSString *sha = url.stringByDeletingLastPathComponent.lastPathComponent;\n    NSUInteger size = [assetIndex', '''    NSString *sha = assetIndex[@"sha1"] ?: url.stringByDeletingLastPathComponent.lastPathComponent;
    NSUInteger size = [assetIndex''')
    change(download, '        self.metadata[@"assetIndexObj"] = parseJSONFromFile(path);', '''
        NSDictionary *index = parseJSONFromFile(path);
        if (![index[@"objects"] isKindOfClass:NSDictionary.class]) {
            [self finishDownloadWithErrorString:@"Индекс ресурсов повреждён. Включите проверку файлов и повторите загрузку."];
            return;
        }
        self.metadata[@"assetIndexObj"] = index;''')
    # AFNetworking reports byte completion before the destination and SHA callbacks.
    # Hold one unit of parent progress until all queued binary files are verified.
    change(download, '            if (success) success();', '''            if (success) success();
            else if (self.oxVerified) self.oxVerified.completedUnitCount++;''')
    replace_range(download, '            NSArray *libTasks =', '            [libTasks makeObjectsPerformSelector:', '''
            NSArray *libTasks = [self downloadClientLibraries];
            if (self.progress.cancelled) return;
            NSArray *assetTasks = [self downloadClientAssets];
            if (self.progress.cancelled) return;
            int64_t count = libTasks.count + assetTasks.count;
            self.textProgress.totalUnitCount = self.progress.totalUnitCount;
            self.oxVerified = [NSProgress progressWithTotalUnitCount:MAX(1, count)];
            [self.progress addChild:self.oxVerified withPendingUnitCount:1];
            if (count == 0) self.oxVerified.completedUnitCount = 1;
''')
    # Keep readiness and subsequent requests in sync with the selected network policy.
    change(nav, '    [self fetchRemoteVersionList];', '''    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(oxNetworkChanged:) name:@"OXNetworkChanged" object:nil];
    [self fetchRemoteVersionList];''')
    change(nav, '- (void)fetchRemoteVersionList {', '''
- (void)oxNetworkChanged:(NSNotification *)notification {
    if (!self.task) [self fetchRemoteVersionList];
}
- (void)fetchRemoteVersionList {''')
    change(nav, '@property(nonatomic) MinecraftResourceDownloadTask* task;', '''@property(nonatomic) MinecraftResourceDownloadTask* task;
@property(nonatomic, strong) NSURLSessionDataTask *oxManifest;''')
    replace_range(nav, '    AFHTTPSessionManager *manager = [AFHTTPSessionManager manager];',
                  '    [manager GET:@"https://piston-meta.', '''
    [self.oxManifest cancel];
    self.oxManifest = nil;
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"ox.cacheOnly"]) {
        [(id)(self.buttonInstall ?: self.buttonInstallItem) setEnabled:YES];
        return;
    }
    NSURLSessionConfiguration *config = [NSURLSessionConfiguration defaultSessionConfiguration];
    config.allowsCellularAccess = ![NSUserDefaults.standardUserDefaults boolForKey:@"ox.wifi"];
    config.timeoutIntervalForRequest = 12;
    AFHTTPSessionManager *manager = [[AFHTTPSessionManager alloc] initWithSessionConfiguration:config];
    self.oxManifest =''')
    change(nav, '        [remoteVersionList addObjectsFromArray:', '''        if (task != self.oxManifest) return;
        dispatch_async(dispatch_get_main_queue(), ^{ [NSNotificationCenter.defaultCenter postNotificationName:@"OXManifestChanged" object:nil]; });
        [remoteVersionList addObjectsFromArray:''')
    change(nav, '        NSDebugLog(@"[VersionList] Warning: Unable to fetch version list:', '''        if (operation != self.oxManifest) return;
        [NSNotificationCenter.defaultCenter postNotificationName:@"OXManifestChanged" object:nil];
        NSDebugLog(@"[VersionList] Warning: Unable to fetch version list:''')
    change(nav, '    NSDictionary *object = [remoteVersionList filteredArrayUsingPredicate:', '''    if ([NSUserDefaults.standardUserDefaults boolForKey:@"ox.cacheOnly"] && [versionId hasPrefix:@"latest-"]) {
        versionId = getPrefObject([versionId isEqual:@"latest-release"] ? @"internal.latest_version.release" : @"internal.latest_version.snapshot");
    }
    if (!versionId.length) {
        [self setInteractionEnabled:YES forDownloading:YES];
        showDialog(@"ObsidianX", @"Выберите конкретную версию, например 1.20.5.");
        return;
    }
    NSDictionary *object = [remoteVersionList filteredArrayUsingPredicate:''')
    change(nav, '        if (!progress.finished) return;', '''        if (!progress.finished || object != self.task.progress || self.task.progress.cancelled) return;''')
    change(nav, '        progress.estimatedTimeRemaining = @((progress.totalUnitCount - completedUnitCount) / throughput);',
           '        progress.estimatedTimeRemaining = throughput > 0 ? @((progress.totalUnitCount - completedUnitCount) / throughput) : nil;')
