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
    shutil.copyfile(src/"Landscape.png", native/"resources/OXLandscape.png")
    shutil.copyfile(src/"Home.m", native/"LauncherNewsViewController.m")
    split = "LauncherSplitViewController.m"
    change(split, '#import "LauncherProfilesViewController.h"', '#import "LauncherNewsViewController.h"')
    change(split, '[[LauncherProfilesViewController alloc] init]', '[LauncherNewsViewController new]')
    change(split, 'detailVc.toolbarHidden = NO;', 'detailVc.toolbarHidden = YES;')
    menu = "LauncherMenuViewController.m"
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
    change(account, '#import "BaseAuthenticator.h"', '''#import "BaseAuthenticator.h"
#import <CommonCrypto/CommonDigest.h>
static NSString *OXOfflineID(NSString *name) {
    NSData *bytes = [[@"OfflinePlayer:" stringByAppendingString:name] dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char uuid[CC_MD5_DIGEST_LENGTH];
    CC_MD5(bytes.bytes, (CC_LONG)bytes.length, uuid);
    uuid[6] = (uuid[6] & 15) | 0x30;
    uuid[8] = (uuid[8] & 63) | 0x80;
    return [[[NSUUID alloc] initWithUUIDBytes:uuid] UUIDString].lowercaseString;
}''')
    change(account, '@"00000000-0000-0000-0000-000000000000"', 'OXOfflineID(self.authData[@"username"])')
    change(account, '- (void)loginWithCallback:', '''
- (id)initWithData:(NSMutableDictionary *)data {
    if ((self = [super initWithData:data]) &&
        [data[@"profileId"] isEqual:@"00000000-0000-0000-0000-000000000000"] &&
        [data[@"username"] length] && !data[@"xboxGamertag"]) {
        data[@"profileId"] = OXOfflineID(data[@"username"]);
        [self saveChanges];
    }
    return self;
}
- (void)loginWithCallback:''')
    # Local game files come from the same public manifest endpoints. No online credentials.
    download = "MinecraftResourceDownloadTask.m"
    replace_range(download, '    } else if (![self checkAccessWithDialog:YES])', '    NSString *name = altName', '''
    }
    NSURL *source = [NSURL URLWithString:url];
    NSSet *hosts = [NSSet setWithArray:@[@"piston-meta.mojang.com", @"piston-data.mojang.com",
        @"launcher.mojang.com", @"launchermeta.mojang.com", @"libraries.minecraft.net",
        @"resources.download.minecraft.net"]];
    if (![BaseAuthenticator.current isKindOfClass:LocalAuthenticator.class] ||
        ![source.scheme.lowercaseString isEqual:@"https"] || ![hosts containsObject:source.host.lowercaseString]) {
        [self finishDownloadWithErrorString:[NSString stringWithFormat:@"Для локального профиля недоступен источник %@", source.host ?: @"—"]];
        return nil;
    }

''')
    replace_range(download, '// Check if the account has permission to download', '// Check SHA of the file', '')
