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

static UIColor *OXColor(unsigned n) {
    return [UIColor colorWithRed:((n>>16)&255)/255. green:((n>>8)&255)/255. blue:(n&255)/255. alpha:1];
}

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

@interface LauncherNewsViewController ()
@property(nonatomic,strong) UIButton *player, *play, *version;
@property(nonatomic,strong) UILabel *thermal, *memory;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,strong) UIImageView *hero;
@property(nonatomic,strong) UILabel *caption;
@property(nonatomic,strong) UIStackView *stats;
@property(nonatomic,strong) UIImageView *mark;
@property(nonatomic,strong) UILabel *build, *brand;
@property(nonatomic,strong) UIButton *support;
@property(nonatomic,strong) UIButton *mods, *controls;
@property(nonatomic,strong) CAGradientLayer *glow, *shade;
@property(nonatomic,strong) UILabel *subtitle;
@property(nonatomic,strong) UIButton *optionsButton;
@end

// A stack view can resize its children after the controller has finished layout.
// Keep each gradient tied directly to its own view, including compact transitions.
@interface OXGradient : UIView
@end
@implementation OXGradient
+ (Class)layerClass { return CAGradientLayer.class; }
@end

static CAGradientLayer *OXBackground(UIView *host) {
    OXGradient *view = [OXGradient new];
    view.userInteractionEnabled = NO;
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [host insertSubview:view atIndex:0];
    [NSLayoutConstraint activateConstraints:@[
        [view.leadingAnchor constraintEqualToAnchor:host.leadingAnchor],
        [view.trailingAnchor constraintEqualToAnchor:host.trailingAnchor],
        [view.topAnchor constraintEqualToAnchor:host.topAnchor],
        [view.bottomAnchor constraintEqualToAnchor:host.bottomAnchor]
    ]];
    return (CAGradientLayer *)view.layer;
}

@implementation LauncherNewsViewController
- (instancetype)init {
    if ((self = [super init])) self.title = @"Главная";
    return self;
}
- (NSString *)imageName { return @"MenuNews"; }

- (UILabel *)label:(NSString *)name size:(CGFloat)size color:(unsigned)color {
    UILabel *l = [UILabel new];
    l.text = name;
    l.font = [UIFont systemFontOfSize:size weight:UIFontWeightSemibold];
    l.textColor = OXColor(color);
    l.adjustsFontSizeToFitWidth = YES;
    l.minimumScaleFactor = 0.65;
    return l;
}
- (UIButton *)row:(NSString *)name icon:(NSString *)symbol action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    b.titleLabel.adjustsFontSizeToFitWidth = YES;
    b.titleLabel.minimumScaleFactor = .55;
    b.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    b.contentEdgeInsets = UIEdgeInsetsMake(0,12,0,12);
    b.titleEdgeInsets = UIEdgeInsetsMake(0,6,0,-6);
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [b setTitle:name forState:UIControlStateNormal];
    [b setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    b.layer.cornerRadius = 15;
    b.layer.cornerCurve = kCACornerCurveContinuous;
    b.layer.borderColor = [UIColor.whiteColor colorWithAlphaComponent:.14].CGColor;
    b.layer.borderWidth = 0.7;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:b];
    return b;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.hero = [[UIImageView alloc] initWithImage:[UIImage imageNamed:OXCover()]];
    self.hero.clipsToBounds = YES;
    self.hero.contentMode = UIViewContentModeScaleAspectFill;
    [self.view addSubview:self.hero];
    self.shade = OXBackground(self.hero);
    self.shade.startPoint = CGPointMake(0,0.5);
    self.shade.endPoint = CGPointMake(1,0.5);
    self.mark = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"OXMark"]];
    self.mark.clipsToBounds = YES;
    self.mark.layer.cornerRadius = 12;
    self.brand = [self label:@"ObsidianX" size:23 color:0xffffff];
    self.brand.font = [UIFont systemFontOfSize:52 weight:UIFontWeightBlack];
    NSMutableAttributedString *wordmark=[[NSMutableAttributedString alloc] initWithString:@"ObsidianX" attributes:@{NSKernAttributeName:@(-2.4)}];
    [wordmark addAttribute:NSForegroundColorAttributeName value:OXRGB(0xff385d) range:NSMakeRange(8,1)];
    self.brand.attributedText=wordmark;
    self.build = [self label:@"1.1409    /    PRE" size:11 color:0xffb1c7];
    self.build.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightBold];
    self.caption = [self label:@"" size:12 color:0xd9baff];
    self.subtitle = [self label:@"" size:12 color:0xe5d7ef];
    self.thermal = [self label:@"" size:13 color:0x8ee8cc];
    self.memory = [self label:@"" size:12 color:0xd5cddd];
    self.stats = [[UIStackView alloc] initWithArrangedSubviews:@[self.thermal,self.memory]];
    self.stats.distribution = UIStackViewDistributionFillEqually;
    self.stats.layer.cornerRadius = 15;
    self.stats.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:.57];
    self.thermal.textAlignment = self.memory.textAlignment = NSTextAlignmentCenter;
    for (UIView *v in @[self.mark,self.brand,self.build,self.caption,self.subtitle,self.stats]) [self.view addSubview:v];
    self.player = [self row:@"" icon:@"person.crop.circle.fill" action:@selector(choose)];
    self.version = [self row:@"" icon:@"chevron.down.circle.fill" action:@selector(profiles)];
    self.version.layer.borderWidth = .7;
    self.version.backgroundColor = [OXPanel() colorWithAlphaComponent:.68];
    self.version.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    self.version.contentEdgeInsets = UIEdgeInsetsMake(0,14,0,7);
    self.version.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    self.play = [self row:@"Играть" icon:@"play.fill" action:@selector(start:)];
    self.optionsButton = [self row:@"Настройки" icon:@"slider.horizontal.3" action:@selector(options)];
    self.mods = [self row:@"Моды" icon:@"shippingbox.fill" action:@selector(openMods)];
    self.controls = [self row:@"Управление" icon:@"gamecontroller.fill" action:@selector(openControls)];
    self.support = [self row:@"Отчёт" icon:@"waveform.path.ecg" action:@selector(report)];
    for (UIButton *btn in @[self.controls,self.mods,self.support,self.optionsButton]) {
        btn.accessibilityLabel = btn.currentTitle;
        [btn setTitle:nil forState:UIControlStateNormal];
        btn.contentEdgeInsets=UIEdgeInsetsZero;
        btn.layer.cornerRadius=16;
        [btn setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightSemibold] forImageInState:UIControlStateNormal];
    }
    self.player.accessibilityIdentifier = @"ox.player";
    self.version.accessibilityIdentifier = @"ox.version";
    self.play.accessibilityIdentifier = @"ox.play";
    self.play.clipsToBounds = YES;
    self.play.tintColor = UIColor.whiteColor;
    self.play.titleLabel.font = [UIFont systemFontOfSize:21 weight:UIFontWeightBold];
    self.glow = OXBackground(self.play);
    self.glow.startPoint = CGPointMake(0,0.25);
    self.glow.endPoint = CGPointMake(1,0.75);
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(playerChanged:) name:@"OXPlayerChanged" object:nil];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect safe = UIEdgeInsetsInsetRect(self.view.bounds,self.view.safeAreaInsets);
    CGFloat w = safe.size.width, h = safe.size.height;
    CGFloat x = CGRectGetMinX(safe)+12, y=CGRectGetMinY(safe);
    CGFloat side=MIN(54,MAX(44,(h-48)/5));
    self.hero.frame = self.view.bounds;
    self.mark.frame=CGRectMake(x+3,y+13,side-6,side-6);
    NSInteger index=0;
    for (UIButton *btn in @[self.controls,self.mods,self.support,self.optionsButton]) {
        btn.frame=CGRectMake(x,CGRectGetMaxY(safe)-10-(4-index)*side-(3-index)*6,side,side);
        index++;
    }
    CGFloat left=x+side+MAX(22,w*.047);
    CGFloat width=MIN(396,w*(OXInt(@"ox.compact",0) ? .34 : .405));
    CGFloat right=CGRectGetMaxX(safe)-14;
    CGFloat by=y+MAX(60,(h-226)*.52);
    self.build.frame=CGRectMake(left,y+15,width,28);
    self.player.frame=CGRectMake(right-MIN(186,w*.27),y+8,MIN(186,w*.27),44);
    self.caption.frame=CGRectMake(left,by,width,17);
    self.brand.frame=CGRectMake(left-2,by+15,width+16,60);
    self.subtitle.frame=CGRectMake(left,by+79,width,19);
    self.version.frame=CGRectMake(left,by+112,width,44);
    self.play.frame=CGRectMake(left,by+166,width,MIN(62,h*.16));
    self.stats.frame=CGRectMake(right-186,CGRectGetMaxY(safe)-47,186,36);
    self.stats.hidden=OXInt(@"ox.hideStats",0);

}
- (void)report { OXShareDiagnostics(self,self.support); }
- (void)playerChanged:(NSNotification *)n { [self refresh]; }
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setToolbarHidden:YES animated:animated];
    self.hero.image = [UIImage imageNamed:OXCover()];
    OXStyle(self);
    [self.navigationController setNavigationBarHidden:YES animated:animated];
    self.shade.colors = @[(id)[OXBase() colorWithAlphaComponent:.86].CGColor,
                         (id)[OXBase() colorWithAlphaComponent:.52].CGColor,(id)UIColor.clearColor.CGColor];
    self.shade.locations = @[@0,@.38,@.75];
    self.glow.colors = @[(id)OXRGB(0x8335ed).CGColor,(id)OXRGB(0xd62368).CGColor,(id)OXRGB(0xf01e42).CGColor];
    if (OXInt(@"ox.accent",0)) self.glow.colors = @[(id)OXRGB(0x511c77).CGColor,(id)OXAccent().CGColor];
    self.version.tintColor = OXAccent();
    for (UIButton *button in @[self.player,self.controls,self.mods,self.support,self.optionsButton]) {
        button.backgroundColor = [OXPanel() colorWithAlphaComponent:.86];
        button.tintColor = OXAccent();
    }
    [self.view setNeedsLayout];
    [self refresh];
    __weak typeof(self) weakSelf = self;
    [self.timer invalidate];
    self.timer = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer){ [weakSelf refresh]; }];
    self.timer.tolerance = .2;
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [self.timer invalidate];
    self.timer = nil;
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.navigationController setNavigationBarHidden:NO animated:animated];
}
- (void)refresh {
    NSString *nick = BaseAuthenticator.current.authData[@"username"];
    NSString *version = PLProfiles.current.selectedProfile[@"lastVersionId"] ?: @"Выбрать версию";
    LauncherNavigationController *nav = (id)self.navigationController;
    BOOL busy = [nav oxIsBusy];
    self.player.enabled = self.version.enabled = self.optionsButton.enabled = self.mods.enabled = self.controls.enabled = !busy;
    NSString *mc = [version hasPrefix:@"fabric-loader-"] ? [version componentsSeparatedByString:@"-"].lastObject : version;
    NSString *jit = isJITEnabled(false) ? @"JAVA EDITION   /   JIT АКТИВЕН" : @"JAVA EDITION   /   НУЖЕН JIT";
    self.caption.text = OXInt(@"ox.cacheOnly",0) ? @"ТОЛЬКО КЭШ" : jit;
    self.subtitle.text = [NSString stringWithFormat:@"Java %ld    /    %.0f %%    /    %@", (long)OXJavaForVersion(mc),getPrefFloat(@"video.resolution"), OXBudget() ? [NSString stringWithFormat:@"CPU %d   Фон %d",OXBudget(),OXChunkBudget(OXBudget())] : @"Стандарт"];
    [self.player setTitle:nick.length ? [@"Офлайн  ·  " stringByAppendingString:nick] : @"Задать ник" forState:UIControlStateNormal];
    [self.version setTitle:[NSString stringWithFormat:@"%@ %@", [version hasPrefix:@"fabric-"] ? @"Fabric" : @"Minecraft", mc] forState:UIControlStateNormal];
    NSString *title = busy ? [NSString stringWithFormat:@"Загрузка  %.0f%%   ·   Подробнее", nav.progressViewMain.progress*100] : (nick.length ? @"Играть" : @"Выбрать ник");
    if (!self.play.enabled) title = @"Проверка версий…";
    [self.play setTitle:title forState:UIControlStateNormal];
    NSInteger heat = NSProcessInfo.processInfo.thermalState;
    self.thermal.text = (@[@"●  Норма",@"●  Тёплый",@"●  Горячий",@"●  Перегрев"])[MIN(3,MAX(0,heat))];
    self.thermal.textColor = OXColor(heat >= 2 ? 0xff997b : 0x85e2bc);
    self.memory.text = [NSString stringWithFormat:@"ОЗУ  %.1f ГБ",NSProcessInfo.processInfo.physicalMemory/1073741824.];
}
- (void)choose { OXChoose(self); }
- (void)profiles { OXPush(self,[OXCatalog new]); }
- (void)openMods { OXPush(self,[OXMods new]); }
- (void)openControls { OXPush(self,[OXStudio new]); }
- (void)options { [self.navigationController pushViewController:[OXSettings new] animated:YES]; }
- (void)start:(UIButton *)button {
    if (!BaseAuthenticator.current) { [self choose]; return; }
    UIImpactFeedbackGenerator *h = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    if (!getPrefBool(@"control.disable_haptics")) [h impactOccurred];
    LauncherNavigationController *nav = (id)self.navigationController;
    [nav performInstallOrShowDetails:button];
    [self refresh];
}
@end
