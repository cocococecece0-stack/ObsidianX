// SPDX-License-Identifier: GPL-3.0-only
#import "OXSettings.h"
#import "OXDiagnostic.h"
#import "OXTheme.h"
#import "OXStudio.h"
#import "LauncherPreferences.h"
#import "LauncherPreferencesViewController.h"

#import "LauncherNavigationController.h"
#import "authenticator/BaseAuthenticator.h"

@interface LauncherNavigationController (OXEditor)
- (void)enterCustomControls;
@end

@interface OXSettings () <UITableViewDelegate,UITableViewDataSource>
@property(nonatomic) NSInteger page;
@property(nonatomic,strong) UITableView *table;
@property(nonatomic,strong) UIStackView *rail;
@property(nonatomic,strong) NSArray *pages;
@end

@implementation OXSettings
- (instancetype)init { return [self initWithPage:0]; }
- (instancetype)initWithPage:(NSInteger)page {
    if ((self = [super initWithNibName:nil bundle:nil])) { self.page = page; self.title = @"Настройки"; }
    return self;
}
- (NSString *)imageName { return @"MenuSettings"; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.pages = @[
        @[@"Сессия",@"play.circle.fill",@[
            @[@"profile",@"Локальный игрок"],@[@"ox.cacheOnly",@"Только из кэша"],@[@"ox.wifi",@"Загружать по Wi-Fi"],
            @[@"diagnostics",@"Поделиться диагностикой"],
            @[@"ox.guardSwipe",@"Защита от свайпа снизу"],@[@"ox.hud",@"Плашка FPS и нагрева"],@[@"ox.fullHUD",@"Расширенная плашка"],@[@"ox.opacity",@"Фон плашки",@[@35,@55,@75,@95]],
            @[@"ox.jank",@"Пиковая задержка кадра"],@[@"ox.cpu",@"Загрузка CPU на плашке"],@[@"ox.trace",@"Записывать замеры в CSV"],@[@"resetHUD",@"Сбросить положение плашки"],@[@"general.debug_logging",@"Подробный журнал"]]],
        @[@"Система",@"cpu",@[
            @[@"cool",@"Снизить фоновую нагрузку"],@[@"!ox.unpaced",@"Синхронизация с экраном"],
            @[@"java.auto_ram",@"Автоподбор памяти"],@[@"java.allocated_memory",@"Память Java, МиБ",@[@512,@640,@768,@896,@1024,@1280,@1536,@2048]],@[@"workers",@"Параллелизм Java"],@[@"ox.background",@"Потоки чанков · 0 авто",@[@0,@1,@2,@3]],@[@"!ox.legacyWait",@"Ожидание событий GLFW"],@[@"!ox.noStats",@"Сканировать потоки CPU"],@[@"video.resolution",@"Разрешение, %",@[@50,@65,@75,@85,@100,@125,@150]],
            @[@"ox.light",@"Лёгкая графика (по выбору)"],
            @[@"ox.chunks",@"Дальность в чанках",@[@2,@3,@4,@5,@6,@8]],@[@"ox.blend",@"Смешивание биомов",@[@0,@1,@2,@3,@5]],@[@"ox.entities",@"Дальность существ, %",@[@50,@75,@100]],@[@"ox.ao",@"Мягкое освещение"],@[@"renderer",@"Рендерер"],
            @[@"video.silence_other_audio",@"Останавливать музыку"],@[@"video.performance_hud",@"Диагностика Metal"]]],
        @[@"Управление",@"gamecontroller.fill",@[
            @[@"studio",@"Схема кнопок"],@[@"touch",@"Профиль управления"],
            @[@"control.button_scale",@"Размер кнопок",@[@65,@80,@90,@100,@110,@125,@150,@175,@200]],
            @[@"control.mouse_speed",@"Скорость курсора",@[@50,@75,@90,@100,@125,@150,@200]],
            @[@"control.press_duration",@"Удержание, мс",@[@180,@240,@320,@400,@500,@650]],
            @[@"!control.disable_haptics",@"Вибрация"],@[@"control.virtmouse_enable",@"Виртуальная мышь"],
            @[@"control.gesture_mouse",@"Жесты мыши"],@[@"control.gesture_hotbar",@"Жесты панели предметов"],
            @[@"control.slideable_hotbar",@"Выбор предмета свайпом"],@[@"control.gyroscope_enable",@"Гироскоп"],
            @[@"control.gyroscope_sensitivity",@"Гироскоп, %",@[@25,@50,@75,@100,@125,@150,@200]],
            @[@"control.gyroscope_invert_x_axis",@"Инверсия оси X"],@[@"control.hardware_hide",@"Прятать кнопки с геймпадом"]]],
        @[@"Обложки",@"photo.stack",@[
            @[@"accent",@"Акцент"],@[@"ox.black",@"Чёрный фон OLED"],@[@"ox.mountains",@"Горы"],
            @[@"ox.compact",@"Компактный запуск"],@[@"ox.island",@"Острова"],@[@"ox.eclipse",@"Затмение"],@[@"ox.sunset",@"Закат"],@[@"!ox.hideStats",@"Память и нагрев на главной"]]],
        @[@"О проекте",@"info.circle.fill",@[
            @[@"author",@"vadimkapipirka"],@[@"repo",@"Код и предложения"],
            @[@"info",@"ObsidianX  1.1501 pre"],@[@"license",@"Игровая основа и лицензия"]]]
    ];
    UIImageView *art = [[UIImageView alloc] initWithImage:OXLoadArt(OXCover(),768)];
    art.frame = self.view.bounds;
    art.contentMode = UIViewContentModeScaleAspectFill;
    art.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    art.alpha = .16;
    [self.view addSubview:art];
    self.rail = [UIStackView new];
    self.rail.axis = UILayoutConstraintAxisVertical;
    self.rail.spacing = 4;
    self.rail.distribution = UIStackViewDistributionFillEqually;
    self.table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.table.delegate = self; self.table.dataSource = self;
    self.table.backgroundColor = UIColor.clearColor;
    self.table.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.table.rowHeight = UITableViewAutomaticDimension; self.table.estimatedRowHeight = 60;
    self.table.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    for (NSInteger i = 0; i < self.pages.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.tag = i;
        [b setImage:[UIImage systemImageNamed:self.pages[i][1]] forState:UIControlStateNormal];
        [b setTitle:[@"  " stringByAppendingString:self.pages[i][0]] forState:UIControlStateNormal];
        b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        b.contentEdgeInsets = UIEdgeInsetsMake(0,15,0,5);
        b.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        b.titleLabel.adjustsFontSizeToFitWidth = YES;
        b.layer.cornerRadius = 12;
        b.titleLabel.minimumScaleFactor = .6;
        [b addTarget:self action:@selector(tab:) forControlEvents:UIControlEventTouchUpInside];
        [self.rail addArrangedSubview:b];
    }
    for (UIView *v in @[self.rail,self.table]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [self.view addSubview:v];
    }
    UILayoutGuide *g = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.rail.bottomAnchor constraintEqualToAnchor:g.bottomAnchor constant:-8],
        [self.rail.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:14],
        [self.rail.widthAnchor constraintEqualToAnchor:g.widthAnchor multiplier:.26],
        [self.rail.topAnchor constraintEqualToAnchor:g.topAnchor constant:4],
        [self.table.topAnchor constraintEqualToAnchor:g.topAnchor constant:4],
        [self.table.leadingAnchor constraintEqualToAnchor:self.rail.trailingAnchor constant:14],
        [self.table.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-14],
        [self.table.bottomAnchor constraintEqualToAnchor:g.bottomAnchor]
    ]];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(update:) name:@"OXPlayerChanged" object:nil];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:NO animated:NO];
    [self.navigationController setToolbarHidden:YES animated:NO];
    [self apply];
}
- (void)update:(NSNotification *)note { [self apply]; }
- (void)tab:(UIButton *)b {
    self.page = b.tag;
    [self apply];
    [self.table setContentOffset:CGPointZero animated:NO];
}
- (void)apply {
    OXStyle(self);
    self.title = self.pages[self.page][0];
    for (UIButton *button in self.rail.arrangedSubviews) {
        BOOL on = button.tag == self.page;
        button.accessibilityTraits = UIAccessibilityTraitButton | (on ? UIAccessibilityTraitSelected : 0);
        OXPaint(button,on ? OXSelected : OXPanelFace);
        button.tintColor = on ? UIColor.whiteColor : OXAccent();
        [button setTitleColor:on ? UIColor.whiteColor : OXRGB(0xdcd5ed) forState:UIControlStateNormal];
    }
    [self.table reloadData];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)section { return [self.pages[self.page][2] count]; }
- (NSInteger)value:(NSString *)key {
    if ([key hasPrefix:@"ox."]) {
        NSDictionary *defaults = @{@"ox.opacity":@75,@"ox.chunks":@4,@"ox.hud":@1,@"ox.light":@0,@"ox.entities":@75,@"ox.noStats":@1};
        return OXInt(key,[defaults[key] integerValue]);
    }
    return [getPrefObject(key) integerValue];
}
- (NSString *)detail:(NSString *)key {
    if ([key isEqual:@"renderer"]) return getPrefObject(@"video.renderer") ?: @"auto";
    if ([key isEqual:@"profile"]) return BaseAuthenticator.current.authData[@"username"] ?: @"Выбрать";
    if ([key isEqual:@"license"]) return @"Открытый код  ·  GPLv3";
    if ([key isEqual:@"info"]) return @"ARM64   /   Java 8 · 17 · 21 · 25";
    if ([key isEqual:@"author"]) return @"Автор   /   Telegram";
    if ([key isEqual:@"diagnostics"]) return @"Ошибки и последние 120 замеров. Перед отправкой откроется просмотр.";
    if ([key isEqual:@"repo"]) return @"GitHub";
    if ([key isEqual:@"accent"]) return (@[@"Фиолетовый / кармин",@"Кармин",@"Мята",@"Янтарь"])[MIN(3,MAX(0,OXInt(@"ox.accent",0)))];
    if ([key isEqual:@"!ox.legacyWait"]) return @"Даёт процессору отдыхать между событиями. Сравните плавность после перезапуска игры.";
    if ([key isEqual:@"ox.background"]) return @"Авто на 4 ГБ — один рабочий поток чанков. Не меняет режим «Стандарт JVM».";
    if ([key isEqual:@"ox.jank"]) return @"Самый длинный интервал между кадрами за последнюю секунду.";
    if ([key isEqual:@"ox.eclipse"]) return @"Отключите все обложки для возврата к кристаллу.";
    if ([key isEqual:@"control.button_scale"]) return @"Общий множитель поверх размеров в редакторе.";
    if ([@[@"ox.blend",@"ox.ao",@"ox.entities",@"ox.chunks"] containsObject:key]) return @"Применяется при следующем запуске с лёгкой графикой.";
    if ([key isEqual:@"ox.cpu"]) return @"100 % соответствует одному ядру.";
    if ([key isEqual:@"ox.trace"]) return @"Один замер в секунду в папке приложения. Включите перед запуском.";
    if ([key isEqual:@"!ox.noStats"]) return @"Оценка CPU по группам потоков. Имена не сохраняются.";
    if ([key isEqual:@"studio"]) return @"Расставьте кнопки для выбранного инстанса, измените размеры и видимость.";
    if ([key isEqual:@"workers"]) {
        int n=OXBudget();
        if (!n) return @"Стандарт JVM · фоновые задачи без дополнительного ограничения";
        return [NSString stringWithFormat:@"%@  ·  JVM %d  /  фон %d. Применится после перезапуска.",
             OXInt(@"ox.workers",0)==0?@"Авто":@"Вручную",n,OXChunkBudget(n)];
    }
    if ([key isEqual:@"ox.light"]) return @"Простая графика, минимум частиц. Применяется при запуске.";
    if ([key isEqual:@"ox.cacheOnly"]) return @"Без загрузки файлов игры. Сначала установите выбранную версию.";
    if ([key isEqual:@"ox.guardSwipe"]) return @"Выключено — iOS скрывает полоску при бездействии. Включено — приоритет игре у нижнего и правого края, полоска может остаться.";
    if ([key isEqual:@"ox.hud"]) return @"Зелёный — норма, жёлтый — тепло, оранжевый — горячо, красный — предупреждение. Плашку можно двигать.";
    if ([key isEqual:@"cool"]) return @"Включает автонастройки JVM и ожидание событий. Отключает диагностику Metal, запись CSV, отладку и сканирование потоков.";
    if ([key isEqual:@"!ox.unpaced"]) return @"Если игра отдаёт кадры быстрее экрана, пропускает лишнюю работу между кадрами.";
    if ([key isEqual:@"java.allocated_memory"]) return @"Ручной лимит применяется только при выключенном автоподборе.";
    if ([key isEqual:@"java.auto_ram"]) return @"Оставляет запас для графики и системы при запуске Java.";
    return nil;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)ip {
    NSArray *row = self.pages[self.page][2][ip.row];
    NSString *key = row[0];
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.backgroundColor = UIColor.clearColor;
    OXPlate *bg = [OXPlate new];
    bg.style=OXList;
    cell.imageView.image = nil;
    cell.imageView.tintColor = OXAccent();
    UIView *container = [UIView new]; [container addSubview:bg];
    bg.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[[bg.leftAnchor constraintEqualToAnchor:container.leftAnchor],[bg.rightAnchor constraintEqualToAnchor:container.rightAnchor],[bg.topAnchor constraintEqualToAnchor:container.topAnchor constant:3],[bg.bottomAnchor constraintEqualToAnchor:container.bottomAnchor constant:-3]]];
    cell.backgroundView = container;
    cell.textLabel.text = row[1]; cell.textLabel.numberOfLines = 0;
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.numberOfLines = 0;
    cell.detailTextLabel.textColor = OXRGB(0xc8bdd8);
    cell.detailTextLabel.text = [self detail:key];
    cell.contentView.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(15,16,15,12);
    cell.tintColor = OXAccent();
    if ([key isEqual:@"diagnostics"]) {
        cell.imageView.image = [UIImage systemImageNamed:@"square.and.arrow.up"];
        cell.accessibilityIdentifier = @"ox.diagnostics";
    }
    if ([key isEqual:@"author"]) {
        cell.imageView.image = [UIImage systemImageNamed:@"paperplane.circle.fill"];
        cell.imageView.tintColor = OXRGB(0x47bbff);
    }
    if (row.count == 3) {
        UILabel *v = [UILabel new];
        v.text = [NSString stringWithFormat:@"%ld%@",(long)[self value:key], [key isEqual:@"ox.opacity"] || [key isEqual:@"video.resolution"] ? @" %" : @"  ›"];
        v.textColor = OXAccent(); [v sizeToFit]; cell.accessoryView = v;
    } else if ([key containsString:@"."]) {
        UISwitch *s = [UISwitch new]; s.accessibilityIdentifier = key; s.accessibilityLabel = row[1]; s.onTintColor = OXRGB(0xa32c67);
        BOOL inv = [key hasPrefix:@"!"];
        BOOL value = [self value:inv ? [key substringFromIndex:1] : key] != 0;
        s.on = inv ? !value : value;
        [s addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = s;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (![key isEqual:@"info"]) cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    if (@available(iOS 14.0,*)) {
        UIListContentConfiguration *c=[UIListContentConfiguration subtitleCellConfiguration];
        c.text=row[1]; c.secondaryText=[self detail:key];
        c.textProperties.font=[UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
        c.textProperties.color=UIColor.whiteColor;
        c.secondaryTextProperties.color=OXRGB(0xc6bcd6);
        c.secondaryTextProperties.font=[UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
        c.textProperties.numberOfLines=0; c.secondaryTextProperties.numberOfLines=0;
        c.image=cell.imageView.image; c.imageProperties.tintColor=cell.imageView.tintColor;
        c.directionalLayoutMargins=NSDirectionalEdgeInsetsMake(17,18,17,14);
        c.textToSecondaryTextVerticalPadding=5;
        cell.contentConfiguration=c;
    }
    return cell;
}
- (void)toggle:(UISwitch *)toggle {
    NSString *key = toggle.accessibilityIdentifier;
    BOOL on = toggle.on;
    if ([key hasPrefix:@"!"]) { key = [key substringFromIndex:1]; on = !on; }
    if ([key hasPrefix:@"ox."]) OXSet(key,on); else setPrefBool(key,on);
    if ([key isEqual:@"ox.cacheOnly"] || [key isEqual:@"ox.wifi"])
        [[NSNotificationCenter defaultCenter] postNotificationName:@"OXNetworkChanged" object:nil];
    NSArray *covers=@[@"ox.island",@"ox.mountains",@"ox.eclipse",@"ox.sunset"];
    if (on && [covers containsObject:key]) for (NSString *c in covers) if (![c isEqual:key]) OXSet(c,0);

    if ([key isEqual:@"ox.black"] || [covers containsObject:key]) [self apply];
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [table deselectRowAtIndexPath:ip animated:YES];
    NSArray *row = self.pages[self.page][2][ip.row];
    NSString *key = row[0];
    if ([key containsString:@"."] && row.count==2) return;
    if ([key isEqual:@"cool"]) {
        OXSet(@"ox.workers",0); OXSet(@"ox.background",0); OXSet(@"ox.noStats",1);
        OXSet(@"ox.legacyWait",0); OXSet(@"ox.unpaced",0); OXSet(@"ox.trace",0);
        setPrefBool(@"general.debug_logging",NO); setPrefBool(@"video.performance_hud",NO);
        setPrefBool(@"java.auto_ram",YES); [table reloadData];
        self.title=@"Профиль применён"; return;
    }
    if ([key isEqual:@"diagnostics"]) { OXShareDiagnostics(self,table); return; }
    if ([key isEqual:@"profile"]) { OXChoose(self); return; }

    if ([key isEqual:@"studio"]) { OXPush(self,[OXStudio new]); return; }

    if ([key isEqual:@"resetHUD"]) {
        for (NSString *k in @[@"ox.hudX",@"ox.hudY"]) [NSUserDefaults.standardUserDefaults removeObjectForKey:k];
        self.title=@"Положение сброшено"; return;
    }
    NSDictionary *links = @{@"author":@"https://t.me/vadimkapipirka",@"repo":@"https://github.com/cocococecece0-stack/ObsidianX",@"license":@"https://github.com/cocococecece0-stack/ObsidianX/blob/main/THIRD_PARTY.md"};
    if (links[key]) { [UIApplication.sharedApplication openURL:[NSURL URLWithString:links[key]] options:@{} completionHandler:nil]; return; }
    NSArray *values = row.count == 3 ? row[2] : nil;
    if ([key isEqual:@"accent"]) values = @[@"Фиолетовый / кармин",@"Кармин",@"Мята",@"Янтарь"];
    if ([key isEqual:@"renderer"]) values = getRendererNames(NO);
    if ([key isEqual:@"workers"]) values = @[@"Авто по памяти",@"Стандарт JVM",@"2 CPU",@"3 CPU",@"4 CPU"];
    if ([key isEqual:@"touch"]) values = @[@"Точные касания",@"Стандарт",@"Крупные кнопки"];
    if (!values.count) return;
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:row[1] message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [values enumerateObjectsUsingBlock:^(id v, NSUInteger i, BOOL *stop) {
        [menu addAction:[UIAlertAction actionWithTitle:[v description] style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            if ([key isEqual:@"workers"]) {
                OXSet(@"ox.workers",i);
            } else if ([key isEqual:@"touch"]) {
                setPrefFloat(@"control.button_scale", [(@[@80,@100,@125])[i] floatValue]);
                setPrefFloat(@"control.mouse_speed", [(@[@65,@100,@85])[i] floatValue]);
                setPrefFloat(@"control.press_duration", [(@[@240,@400,@450])[i] floatValue]);
            } else if ([key isEqual:@"renderer"]) setPrefObject(@"video.renderer",getRendererKeys(NO)[i]);
            else if ([key isEqual:@"accent"]) OXSet(@"ox.accent",i);
            else if ([key hasPrefix:@"ox."]) OXSet(key,[v integerValue]);
            else setPrefFloat(key,[v floatValue]);
            [self apply];
        }]];
    }];
    [menu addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    menu.popoverPresentationController.sourceView = table;
    menu.popoverPresentationController.sourceRect = [table rectForRowAtIndexPath:ip];
    [self presentViewController:menu animated:YES completion:nil];
}
@end
