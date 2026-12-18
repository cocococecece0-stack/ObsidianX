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
@property(nonatomic,copy) NSArray *lastState;
@property(nonatomic,strong) UIImageView *hero;
@property(nonatomic,strong) UILabel *caption;
@property(nonatomic,strong) UIStackView *stats;
@property(nonatomic,strong) UIImageView *mark;
@property(nonatomic,strong) UILabel *build, *brand;
@property(nonatomic,strong) UIButton *support;
@property(nonatomic,strong) UIButton *mods, *controls;
@property(nonatomic,strong) CAGradientLayer *shade;
@property(nonatomic,strong) OXPlate *glow;
@property(nonatomic,strong) UILabel *subtitle;
@property(nonatomic,strong) UIButton *optionsButton,*libraryButton,*themeButton,*systemButton,*hudButton;
@property(nonatomic,strong) UIView *railBG,*deviceBG;
@property(nonatomic,strong) UILabel *deviceTitle,*instanceTitle;
@property(nonatomic,strong) UIScrollView *slots;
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
    self.hero = [UIImageView new];
    self.hero.clipsToBounds = YES;
    self.hero.contentMode = UIViewContentModeScaleAspectFill;
    [self.view addSubview:self.hero];
    self.shade = OXBackground(self.hero);
    self.shade.startPoint = CGPointMake(0,0.5);
    self.shade.endPoint = CGPointMake(1,0.5);
    self.mark = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"OXMark"]];
    self.mark.clipsToBounds = YES;
    self.mark.layer.cornerRadius = 12;
    self.brand=[self label:@"Minecraft: Java Edition" size:26 color:0xffffff];
    self.brand.font=[UIFont systemFontOfSize:26 weight:UIFontWeightBold];
    self.build=[self label:@"ObsidianX" size:19 color:0xf0cbff];
    self.caption = [self label:@"" size:12 color:0xd9baff];
    self.subtitle = [self label:@"" size:12 color:0xe5d7ef];
    self.thermal = [self label:@"" size:13 color:0x8ee8cc];
    self.memory = [self label:@"" size:12 color:0xd5cddd];
    self.stats = [[UIStackView alloc] initWithArrangedSubviews:@[self.thermal,self.memory]];
    self.stats.distribution = UIStackViewDistributionFillEqually;
    self.stats.layer.cornerRadius = 15;
    self.stats.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:.72];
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
        btn.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightBold];
        btn.contentEdgeInsets=UIEdgeInsetsMake(0,8,0,10);
        btn.layer.cornerRadius=16;
        [btn setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold] forImageInState:UIControlStateNormal];
    }
    self.player.accessibilityIdentifier = @"ox.player";
    self.version.accessibilityIdentifier = @"ox.version";
    self.play.accessibilityIdentifier = @"ox.play";
    self.play.clipsToBounds = YES;
    self.play.tintColor = UIColor.whiteColor;
    self.play.titleLabel.font = [UIFont systemFontOfSize:21 weight:UIFontWeightBold];
    self.glow = OXPaint(self.play,OXPrimary);
    self.hero.layer.cornerRadius=16;
    self.railBG=[UIView new]; self.railBG.backgroundColor=OXRGB(0x1c1329); [self.view insertSubview:self.railBG atIndex:0];
    self.deviceBG=[UIView new]; self.deviceBG.backgroundColor=OXRGB(0x21182f); self.deviceBG.layer.cornerRadius=15;
    [self.view insertSubview:self.deviceBG atIndex:0];
    self.deviceTitle=[self label:@"Устройство" size:16 color:0xffffff]; [self.view addSubview:self.deviceTitle];
    self.instanceTitle=[self label:@"Инстансы" size:15 color:0xffffff]; [self.view addSubview:self.instanceTitle];
    self.slots=[UIScrollView new]; [self.view addSubview:self.slots];
    self.libraryButton=[self row:@"Все" icon:@"square.stack.3d.up" action:@selector(instances)];
    self.themeButton=[self row:@"Оформление" icon:@"paintpalette" action:@selector(themes)];
    self.systemButton=[self row:@"Система" icon:@"cpu" action:@selector(systemPage)];
    self.hudButton=[self row:@"" icon:@"speedometer" action:@selector(hud)];
    self.subtitle.numberOfLines=2;
    for(UIButton *b in @[self.libraryButton,self.themeButton,self.systemButton,self.hudButton]){
        b.titleLabel.font=[UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        b.tintColor=OXAccent(); OXPaint(b,b==self.libraryButton?OXNav:OXPanelFace);
    }
    for(UIButton *b in @[self.controls,self.mods,self.optionsButton,self.support]){
        b.contentHorizontalAlignment=UIControlContentHorizontalAlignmentLeft;
    }
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(playerChanged:) name:@"OXPlayerChanged" object:nil];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect safe = UIEdgeInsetsInsetRect(self.view.bounds,self.view.safeAreaInsets);
    CGFloat w=safe.size.width,h=safe.size.height,l=MIN(210,w*.224),r=MIN(OXInt(@"ox.compact",0)?316:270,w*(OXInt(@"ox.compact",0)?.307:.263));
    CGFloat x=safe.origin.x+l+10,y=safe.origin.y,rx=CGRectGetMaxX(safe)-r,width=w-l-r-22;
    self.hero.frame=CGRectMake(x,y+12,width,h*.39);
    self.railBG.frame=CGRectMake(0,0,safe.origin.x+l,self.view.bounds.size.height);
    self.deviceBG.frame=CGRectMake(rx,y+12,r-6,124);
    self.deviceTitle.frame=CGRectMake(rx+9,y+20,r-20,26);
    self.systemButton.frame=CGRectMake(rx,y+144,r-6,42);
    self.hudButton.frame=CGRectMake(rx,y+191,r-6,42);
    self.themeButton.frame=CGRectMake(rx,y+238,r-6,42);
    CGFloat bottom=y+h*.555+72;
    self.instanceTitle.frame=CGRectMake(x,bottom,width*.52,25);
    self.libraryButton.frame=CGRectMake(x+width*.52,bottom,width*.48,26);
    self.slots.frame=CGRectMake(x,bottom+29,width,MAX(24,y+h-bottom-33));
    CGFloat card=MAX(104,(width-8)/2);
    for(UIView *v in self.slots.subviews)if([v isKindOfClass:UIButton.class])
        v.frame=CGRectMake(v.tag*(card+8),0,card,MIN(74,self.slots.bounds.size.height));
    self.slots.contentSize=CGSizeMake((card+8)*PLProfiles.current.profiles.count,0);
    OXPlaceNodes(safe,OXInt(@"ox.compact",0),@[self.mark,self.controls,self.mods,self.support,self.optionsButton,
        self.build,self.player,self.caption,self.brand,self.subtitle,self.version,self.play,self.stats]);
    self.stats.hidden=OXInt(@"ox.hideStats",0);

}
- (void)themes { OXPush(self,[[OXSettings alloc] initWithPage:3]); }
- (void)systemPage { OXPush(self,[[OXSettings alloc] initWithPage:1]); }
- (void)instances { OXPush(self,[OXInstances new]); }
- (void)hud { OXSet(@"ox.hud",!OXInt(@"ox.hud",1)); [self hudTitle]; }
- (void)hudTitle { [self.hudButton setTitle:OXInt(@"ox.hud",1)?@"FPS   ·   Вкл":@"FPS   ·   Выкл" forState:0]; }
- (void)slot:(UIButton *)sender {
    if ([(LauncherNavigationController *)self.navigationController oxIsBusy]) return;
    NSString *error=[[OXInstances new] activate:sender.accessibilityIdentifier];
    if(error){ [self instances]; return; }
    if([self.navigationController respondsToSelector:@selector(reloadProfileList)]) [(id)self.navigationController reloadProfileList];
    self.lastState=nil; [self refresh]; [self loadSlots];
}
- (void)loadSlots {
    for(UIView *v in self.slots.subviews) if([v isKindOfClass:UIButton.class]) [v removeFromSuperview];
    NSArray *names=[PLProfiles.current.profiles.allKeys sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
    NSInteger i=0;
    for(NSString *name in names) {
        UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem]; b.tag=i++; b.accessibilityIdentifier=name;
        NSString *label=[name isEqual:@"(Default)"]?@"Основной":name;
        [b setTitle:[NSString stringWithFormat:@"%@\n%@",label,PLProfiles.current.profiles[name][@"lastVersionId"]] forState:0];
        b.titleLabel.numberOfLines=2; b.titleLabel.font=[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        [b setTitleColor:UIColor.whiteColor forState:0];
        [b addTarget:self action:@selector(slot:) forControlEvents:UIControlEventTouchUpInside];
        OXPaint(b,[name isEqual:PLProfiles.current.selectedProfileName]?OXSelected:OXPanelFace);
        [self.slots addSubview:b];
    }
    [self.view setNeedsLayout];
}
- (void)report { OXShareDiagnostics(self,self.support); }
- (void)playerChanged:(NSNotification *)n { [self refresh]; }
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setToolbarHidden:YES animated:animated];
    [self loadSlots]; [self hudTitle];
    self.hero.image = OXLoadArt(OXCover(),OXDevicePlan().coverPixels);
    self.lastState = nil;
    OXStyle(self);
    [self.navigationController setNavigationBarHidden:YES animated:animated];
    self.shade.colors = @[(id)[OXBase() colorWithAlphaComponent:.86].CGColor,
                         (id)[OXBase() colorWithAlphaComponent:.52].CGColor,(id)UIColor.clearColor.CGColor];
    self.shade.startPoint=CGPointMake(.5,1); self.shade.endPoint=CGPointMake(.5,0); self.shade.locations = @[@0,@.4,@1];
    self.glow.style=OXPrimary;
    OXPaint(self.version,OXPanelFace);
    self.version.tintColor = OXAccent();
    for (UIButton *button in @[self.player,self.controls,self.mods,self.support,self.optionsButton]) {
        OXPaint(button,button==self.player?OXPanelFace:OXNav);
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
    self.hero.image = nil;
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
    BOOL jitReady = isJITEnabled(false);
    NSString *instance=PLProfiles.current.selectedProfileName ?: @"";
    NSArray *state = @[nick ?: @"",instance,version,@(busy),@(self.play.enabled),@(jitReady),@(NSProcessInfo.processInfo.thermalState)];
    if (!busy && [state isEqual:self.lastState]) return;
    self.lastState = state;
    self.libraryButton.enabled=self.systemButton.enabled=self.themeButton.enabled=self.player.enabled = self.version.enabled = self.optionsButton.enabled = self.mods.enabled = self.controls.enabled = !busy;
    NSString *mc = [version hasPrefix:@"fabric-loader-"] ? [version componentsSeparatedByString:@"-"].lastObject : version;
    NSString *jit = jitReady ? @"JAVA EDITION   /   JIT АКТИВЕН" : @"JAVA EDITION   /   НУЖЕН JIT";
    self.caption.text = OXInt(@"ox.cacheOnly",0) ? @"ТОЛЬКО КЭШ" : jit;
    self.subtitle.text = [NSString stringWithFormat:@"Java %ld     ·     %.0f %%\n%@", (long)OXJavaForVersion(mc),getPrefFloat(@"video.resolution"), OXBudget() ? [NSString stringWithFormat:@"CPU %d   Фон %d",OXBudget(),OXChunkBudget(OXBudget())] : @"Стандарт"];
    [self.player setTitle:nick.length ? [@"Офлайн  ·  " stringByAppendingString:nick] : @"Задать ник" forState:UIControlStateNormal];
    NSString *label = PLProfiles.current.selectedProfile[@"oxID"] ? instance :
        ([version hasPrefix:@"fabric-"] ? @"Fabric" : @"Minecraft");
    [self.version setTitle:[NSString stringWithFormat:@"%@ %@",label,mc] forState:UIControlStateNormal];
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
