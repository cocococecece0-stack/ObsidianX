// ObsidianX Play • GPL-3.0
#import "LauncherNewsViewController.h"
#import "LauncherNavigationController.h"
#import "LauncherPreferences.h"
#import "LauncherProfilesViewController.h"
#import "OXSettings.h"
#import "OXTheme.h"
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
@property(nonatomic,strong) NSLayoutConstraint *heroWidth;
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
    b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    b.contentEdgeInsets = UIEdgeInsetsMake(0, 17, 0, 17);
    b.titleEdgeInsets = UIEdgeInsetsMake(0, 12, 0, 0);
    b.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    b.titleLabel.adjustsFontSizeToFitWidth = YES;
    b.titleLabel.minimumScaleFactor = .65;
    b.tintColor = OXColor(0xc2aaff);
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [b setTitle:name forState:UIControlStateNormal];
    [b setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    b.backgroundColor = OXColor(0x1c1b29);
    b.layer.cornerRadius = 18;
    b.layer.cornerCurve = kCACornerCurveContinuous;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = OXBase();
    UIStackView *columns = [UIStackView new];
    columns.spacing = 18;
    columns.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:columns];
    UILayoutGuide *g = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [columns.leftAnchor constraintEqualToAnchor:g.leftAnchor constant:14],
        [columns.rightAnchor constraintEqualToAnchor:g.rightAnchor constant:-14],
        [columns.topAnchor constraintEqualToAnchor:g.topAnchor constant:14],
        [columns.bottomAnchor constraintEqualToAnchor:g.bottomAnchor constant:-12]
    ]];
    UIImageView *hero = [[UIImageView alloc] initWithImage:[UIImage imageNamed:OXCover()]];
    self.hero = hero;
    hero.clipsToBounds = YES;
    hero.contentMode = UIViewContentModeScaleAspectFill;
    hero.layer.cornerRadius = 26;
    hero.layer.cornerCurve = kCACornerCurveContinuous;
    [columns addArrangedSubview:hero];
    self.shade = OXBackground(hero);
    self.shade.colors = @[(id)[UIColor colorWithRed:.23 green:.02 blue:.13 alpha:.38].CGColor,
                          (id)UIColor.clearColor.CGColor,(id)OXRGB(0x110718).CGColor];
    self.shade.locations = @[@0,@0.36,@1];
    UIImageView *mark = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"OXMark"]];
    mark.clipsToBounds = YES;
    mark.layer.cornerRadius = 11;
    mark.translatesAutoresizingMaskIntoConstraints = NO;
    [hero addSubview:mark];
    UILabel *edition = [self label:@"O B S I D I A N    /    1.0" size:12 color:0xffffff];
    edition.translatesAutoresizingMaskIntoConstraints = NO;
    [hero addSubview:edition];
    self.caption = [self label:@"" size:13 color:0xffafca];
    UILabel *brand = [self label:@"ObsidianX" size:36 color:0xffffff];
    brand.font = [UIFont systemFontOfSize:36 weight:UIFontWeightBlack];
    self.subtitle = [self label:@"" size:14 color:0xe3d9ef];
    self.thermal = [self label:@"" size:13 color:0x8ee8cc];
    self.memory = [self label:@"" size:13 color:0xe0cfe6];
    self.memory.textAlignment = NSTextAlignmentRight;
    self.stats = [[UIStackView alloc] initWithArrangedSubviews:@[self.thermal,self.memory]];
    self.stats.distribution = UIStackViewDistributionFillEqually;
    UIStackView *title = [[UIStackView alloc] initWithArrangedSubviews:@[self.caption,brand,self.subtitle,self.stats]];
    title.axis = UILayoutConstraintAxisVertical;
    title.spacing = 4;
    [title setCustomSpacing:15 afterView:self.subtitle];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    [hero addSubview:title];
    [NSLayoutConstraint activateConstraints:@[
        [mark.leadingAnchor constraintEqualToAnchor:hero.leadingAnchor constant:16],
        [mark.topAnchor constraintEqualToAnchor:hero.topAnchor constant:16],
        [mark.widthAnchor constraintEqualToConstant:36],[mark.heightAnchor constraintEqualToConstant:36],
        [edition.leadingAnchor constraintEqualToAnchor:mark.trailingAnchor constant:10],
        [edition.trailingAnchor constraintEqualToAnchor:hero.trailingAnchor constant:-10],
        [edition.centerYAnchor constraintEqualToAnchor:mark.centerYAnchor],
        [title.leadingAnchor constraintEqualToAnchor:hero.leadingAnchor constant:18],
        [title.trailingAnchor constraintEqualToAnchor:hero.trailingAnchor constant:-18],
        [title.bottomAnchor constraintEqualToAnchor:hero.bottomAnchor constant:-18]
    ]];
    self.player = [self row:@"" icon:@"person.crop.circle.fill" action:@selector(choose)];
    self.version = [self row:@"" icon:@"cube.fill" action:@selector(profiles)];
    self.play = [self row:@"Играть" icon:@"play.fill" action:@selector(start:)];
    self.optionsButton = [self row:@"Настройки" icon:@"gearshape.fill" action:@selector(options)];
    self.mods = [self row:@"Моды" icon:@"square.stack.3d.up.fill" action:@selector(openMods)];
    self.controls = [self row:@"Управление" icon:@"gamecontroller.fill" action:@selector(openControls)];
    self.player.accessibilityIdentifier = @"ox.player";
    self.version.accessibilityIdentifier = @"ox.version";
    self.play.accessibilityIdentifier = @"ox.play";
    self.play.clipsToBounds = YES;
    self.play.tintColor = UIColor.whiteColor;
    self.play.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
    self.play.titleLabel.font = [UIFont systemFontOfSize:21 weight:UIFontWeightBold];
    self.glow = OXBackground(self.play);
    self.glow.startPoint = CGPointMake(0,0.5);
    self.glow.endPoint = CGPointMake(1,0.5);
    UIStackView *pair = [[UIStackView alloc] initWithArrangedSubviews:@[self.controls,self.mods]];
    pair.distribution = UIStackViewDistributionFillEqually;
    pair.spacing = 10;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.player,self.version,self.play,pair,self.optionsButton]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.distribution = UIStackViewDistributionFillEqually;
    stack.spacing = 10;
    [columns addArrangedSubview:stack];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(playerChanged:) name:@"OXPlayerChanged" object:nil];
}
- (void)playerChanged:(NSNotification *)n { [self refresh]; }
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setToolbarHidden:YES animated:animated];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    self.hero.image = [UIImage imageNamed:[defaults boolForKey:@"ox.mountains"] ? @"OXMountains" : @"OXLandscape"];
    OXStyle(self);
    [self.navigationController setNavigationBarHidden:YES animated:animated];
    self.heroWidth.active = NO;
    self.heroWidth = [self.hero.widthAnchor constraintEqualToAnchor:self.hero.superview.widthAnchor multiplier:OXInt(@"ox.compact",0) ? .35 : .48];
    self.heroWidth.active = YES;
    self.glow.colors = @[(id)OXRGB(0x6825c8).CGColor,(id)OXRGB(0xbc164a).CGColor,(id)OXRGB(0xc31030).CGColor];
    if (OXInt(@"ox.accent",0)) self.glow.colors = @[(id)OXRGB(0x611c81).CGColor,(id)OXAccent().CGColor];
    for (UIButton *button in @[self.player,self.version,self.controls,self.mods,self.optionsButton]) {
        button.backgroundColor = OXPanel();
        button.tintColor = OXAccent();
    }
    self.stats.hidden = [defaults boolForKey:@"ox.hideStats"];
    [self refresh];
    __weak typeof(self) weakSelf = self;
    [self.timer invalidate];
    self.timer = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer){ [weakSelf refresh]; }];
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
    NSString *jit = isJITEnabled(false) ? @"JIT АКТИВЕН" : @"JIT НЕ АКТИВЕН";
    self.caption.text = OXInt(@"ox.cacheOnly",0) ? @"ТОЛЬКО КЭШ" : jit;
    self.subtitle.text = [NSString stringWithFormat:@"%@   /   %.0f %%   /   %@", @"ARM64", getPrefFloat(@"video.resolution"), [version hasPrefix:@"fabric-"] ? @"Fabric" : @"Java Edition"];
    [self.player setTitle:nick.length ? [@"Офлайн   /   " stringByAppendingString:nick] : @"Создать локальный профиль" forState:UIControlStateNormal];
    [self.version setTitle:[NSString stringWithFormat:@"%@  %@    /    Java %ld", [version hasPrefix:@"fabric-"] ? @"Fabric" : @"Minecraft", mc, (long)OXJavaForVersion(mc)] forState:UIControlStateNormal];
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
- (void)openControls { OXPush(self,[[OXSettings alloc] initWithPage:2]); }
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
