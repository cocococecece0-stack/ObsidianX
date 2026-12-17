// ObsidianX Play • GPL-3.0
#import "LauncherNewsViewController.h"
#import "LauncherNavigationController.h"
#import "LauncherPreferences.h"
#import "LauncherProfilesViewController.h"
#import "OXSettings.h"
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
@property(nonatomic,strong) NSLayoutConstraint *heroHeight;
@property(nonatomic,strong) UIButton *optionsButton;
@end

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
    [b.heightAnchor constraintEqualToConstant:58].active = YES;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = OXColor(0x0d0c15);
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    UIStackView *stack = [UIStackView new];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];
    UILayoutGuide *guide = scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
        [scroll.leftAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leftAnchor],
        [scroll.rightAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.rightAnchor],
        [stack.topAnchor constraintEqualToAnchor:guide.topAnchor constant:16],
        [stack.bottomAnchor constraintEqualToAnchor:guide.bottomAnchor constant:-24],
        [stack.leftAnchor constraintEqualToAnchor:guide.leftAnchor constant:20],
        [stack.rightAnchor constraintEqualToAnchor:guide.rightAnchor constant:-20],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-40]
    ]];
    UIImageView *hero = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"OXLandscape"]];
    hero.clipsToBounds = YES;
    hero.contentMode = UIViewContentModeScaleAspectFill;
    hero.layer.cornerRadius = 26;
    hero.layer.cornerCurve = kCACornerCurveContinuous;
    self.hero = hero;
    self.heroHeight = [hero.heightAnchor constraintEqualToConstant:174];
    self.heroHeight.active = YES;
    [stack addArrangedSubview:hero];
    UILabel *brand = [self label:@"ObsidianX" size:35 color:0xffffff];
    UILabel *caption = [self label:@"JAVA EDITION    /    ARM64" size:11 color:0xd9ccff];
    self.caption = caption;
    brand.layer.shadowColor = UIColor.blackColor.CGColor;
    brand.layer.shadowOpacity = 0.7;
    brand.layer.shadowOffset = CGSizeMake(0, 2);
    brand.layer.shadowRadius = 6;
    for (UILabel *l in @[brand,caption]) {
        [hero addSubview:l];
        l.translatesAutoresizingMaskIntoConstraints = NO;
        [l.leftAnchor constraintEqualToAnchor:hero.leftAnchor constant:20].active = YES;
        [l.rightAnchor constraintLessThanOrEqualToAnchor:hero.rightAnchor constant:-16].active = YES;
    }
    [brand.bottomAnchor constraintEqualToAnchor:hero.bottomAnchor constant:-16].active = YES;
    [caption.bottomAnchor constraintEqualToAnchor:brand.topAnchor constant:-3].active = YES;
    self.player = [self row:@"Выбрать ник" icon:@"person.crop.circle" action:@selector(choose)];
    self.player.accessibilityIdentifier = @"ox.player";
    [stack addArrangedSubview:self.player];
    self.version = [self row:@"Версии" icon:@"cube" action:@selector(profiles)];
    [stack addArrangedSubview:self.version];
    self.play = [self row:@"Играть" icon:@"play.fill" action:@selector(start:)];
    self.play.accessibilityIdentifier = @"ox.play";
    self.play.backgroundColor = OXColor(0x7650dc);
    self.play.tintColor = UIColor.whiteColor;
    self.play.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
    self.play.titleLabel.font = [UIFont systemFontOfSize:19 weight:UIFontWeightBold];
    [stack addArrangedSubview:self.play];
    [stack setCustomSpacing:22 afterView:self.play];
    self.thermal = [self label:@"" size:14 color:0x85e2bc];
    self.memory = [self label:@"" size:14 color:0xc6bce3];
    self.memory.textAlignment = NSTextAlignmentRight;
    UIStackView *stats = [[UIStackView alloc] initWithArrangedSubviews:@[self.thermal,self.memory]];
    stats.distribution = UIStackViewDistributionFillEqually;
    self.stats = stats;
    [stack addArrangedSubview:stats];
    [stack setCustomSpacing:22 afterView:stats];
    self.optionsButton = [self row:@"Настройки" icon:@"slider.horizontal.3" action:@selector(options)];
    [stack addArrangedSubview:self.optionsButton];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(playerChanged:) name:@"OXPlayerChanged" object:nil];
}
- (void)playerChanged:(NSNotification *)n { [self refresh]; }
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setToolbarHidden:YES animated:animated];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    self.hero.image = [UIImage imageNamed:[defaults boolForKey:@"ox.mountains"] ? @"OXMountains" : @"OXLandscape"];
    self.heroHeight.constant = [defaults boolForKey:@"ox.compact"] ? 108 : 174;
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
    [self.navigationController setToolbarHidden:NO animated:animated];
}
- (void)refresh {
    NSString *nick = BaseAuthenticator.current.authData[@"username"];
    NSString *version = PLProfiles.current.selectedProfile[@"lastVersionId"] ?: @"Выбрать версию";
    LauncherNavigationController *nav = (id)self.navigationController;
    BOOL busy = [nav oxIsBusy];
    self.player.enabled = self.version.enabled = self.optionsButton.enabled = !busy;
    self.caption.text = [NSUserDefaults.standardUserDefaults boolForKey:@"ox.cacheOnly"] ?
        @"ТОЛЬКО КЭШ   /   JAVA 21" : (isJITEnabled(false) ? @"JAVA 21   /   JIT АКТИВЕН" : @"JAVA 21   /   JIT НЕ АКТИВЕН");
    self.play.enabled = busy || !nick.length || [nav oxReady];
    [self.player setTitle:nick.length ? [@"Офлайн   /   " stringByAppendingString:nick] : @"Создать локальный профиль" forState:UIControlStateNormal];
    [self.version setTitle:[NSString stringWithFormat:@"Minecraft  %@    /    Java 21", version] forState:UIControlStateNormal];
    NSString *title = busy ? [NSString stringWithFormat:@"Загрузка  %.0f%%   ·   Подробнее", nav.progressViewMain.progress*100] : (nick.length ? @"Играть" : @"Выбрать ник");
    if (!self.play.enabled) title = @"Проверка версий…";
    [self.play setTitle:title forState:UIControlStateNormal];
    NSInteger heat = NSProcessInfo.processInfo.thermalState;
    self.thermal.text = (@[@"●  Норма",@"●  Тёплый",@"●  Горячий",@"●  Перегрев"])[MIN(3,MAX(0,heat))];
    self.thermal.textColor = OXColor(heat >= 2 ? 0xff997b : 0x85e2bc);
    self.memory.text = [NSString stringWithFormat:@"ОЗУ  %.1f ГБ",NSProcessInfo.processInfo.physicalMemory/1073741824.];
}
- (void)choose { OXChoose(self); }
- (void)profiles { [self.navigationController pushViewController:[LauncherProfilesViewController new] animated:YES]; }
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
