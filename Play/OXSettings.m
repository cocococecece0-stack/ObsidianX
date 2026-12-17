// ObsidianX • GPL-3.0
#import "OXSettings.h"
#import "LauncherPreferences.h"
#import "LauncherPreferencesViewController.h"
#import "authenticator/BaseAuthenticator.h"

@interface OXSettings ()
@property(nonatomic,copy) NSArray *sections;
@property(nonatomic,copy) NSArray *rows;
@end

@implementation OXSettings

- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) self.title = @"Настройки";
    return self;
}
- (NSString *)imageName { return @"MenuSettings"; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.backgroundColor = [UIColor colorWithRed:0.05 green:0.046 blue:0.085 alpha:1];
    self.tableView.tintColor = [UIColor colorWithRed:0.70 green:0.57 blue:1 alpha:1];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 58;
    self.tableView.separatorColor = [UIColor colorWithWhite:1 alpha:0.08];
    self.sections = @[@"Игрок и файлы", @"Главная", @"Графика и звук", @"Управление", @"Система"];
    NSMutableArray *video = [@[
        @[@"resolution",@"Масштаб рендера",@"viewfinder"],
        @[@"video.silence_other_audio",@"Приглушать музыку других приложений",@"speaker.wave.2"]
    ] mutableCopy];
    if (UIScreen.mainScreen.maximumFramesPerSecond > 60)
        [video insertObject:@[@"video.max_framerate",@"Высокая частота экрана",@"speedometer"] atIndex:1];
    if (@available(iOS 16.0, *))
        [video addObject:@[@"video.performance_hud",@"Показатели Metal",@"waveform.path.ecg"]];
    self.rows = @[
       @[@[@"profile",@"Локальный профиль",@"person.crop.circle"],
         @[@"ox.cacheOnly",@"Только из кэша",@"externaldrive"],
         @[@"ox.wifi",@"Загружать только по Wi-Fi",@"wifi"]],
       @[@[@"ox.mountains",@"Панорама с горами",@"photo"],
         @[@"ox.compact",@"Компактная обложка",@"rectangle.compress.vertical"],
         @[@"!ox.hideStats",@"Нагрев и память",@"thermometer"]],
       video,
       @[@[@"!control.disable_haptics",@"Тактильный отклик",@"hand.tap"],
         @[@"control.gyroscope_enable",@"Гироскоп",@"gyroscope"],
         @[@"control.gesture_hotbar",@"Жесты панели предметов",@"hand.draw"],
         @[@"control.slideable_hotbar",@"Выбор предмета свайпом",@"hand.point.up.left"]],
       @[@[@"advanced",@"Расширенные настройки",@"slider.horizontal.3"]]
    ];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reloadProfile:) name:@"OXPlayerChanged" object:nil];
}
- (void)reloadProfile:(NSNotification *)note { [self.tableView reloadData]; }
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setToolbarHidden:YES animated:animated];
    [self.tableView reloadData];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (![self.navigationController.topViewController isKindOfClass:NSClassFromString(@"LauncherNewsViewController")])
        [self.navigationController setToolbarHidden:NO animated:animated];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return self.sections.count; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return [self.rows[section] count]; }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section { return self.sections[section]; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    switch (section) {
        case 0: return @"Для первой установки нужен интернет. Режим кэша отключает загрузку файлов игры. Для активации JIT может потребоваться отдельное приложение.";
        case 2: return @"Меньший масштаб снижает нагрузку на GPU. Показатели Metal доступны при поддержке устройством и рендерером.";
        case 4: return [NSString stringWithFormat:@"ObsidianX %@   ·   Java 21\nИгровая основа — Amethyst iOS, GPLv3.", NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"]];
        default: return nil;
    }
}
- (void)changed:(UISwitch *)sender {
    NSString *key = sender.accessibilityIdentifier;
    BOOL inverted = [key hasPrefix:@"!"];
    if (inverted) key = [key substringFromIndex:1];
    BOOL state = inverted ? !sender.on : sender.on;
    if ([key hasPrefix:@"ox."]) [NSUserDefaults.standardUserDefaults setBool:state forKey:key];
    else setPrefBool(key, state);
    if ([key isEqual:@"ox.cacheOnly"] || [key isEqual:@"ox.wifi"])
        [[NSNotificationCenter defaultCenter] postNotificationName:@"OXNetworkChanged" object:nil];
    if ([key isEqual:@"ox.cacheOnly"]) [self.tableView reloadData];
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)ip {
    NSArray *row = self.rows[ip.section][ip.row];
    NSString *key = row[0];
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.backgroundColor = [UIColor colorWithRed:0.115 green:0.10 blue:0.165 alpha:1];
    cell.textLabel.text = row[1];
    cell.textLabel.numberOfLines = 0;
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.textColor = table.tintColor;
    cell.imageView.image = [UIImage systemImageNamed:row[2]];
    cell.imageView.tintColor = table.tintColor;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    if ([key isEqual:@"profile"]) {
        cell.detailTextLabel.text = BaseAuthenticator.current.authData[@"username"] ?: @"Выбрать ник";
    } else if ([key isEqual:@"resolution"]) {
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%.0f %%",getPrefFloat(@"video.resolution")];
    } else if (![key isEqual:@"advanced"]) {
        UISwitch *toggle = [UISwitch new];
        toggle.accessibilityLabel = row[1];
        toggle.accessibilityIdentifier = key;
        toggle.onTintColor = [UIColor colorWithRed:0.47 green:0.32 blue:0.87 alpha:1];
        BOOL inverted = [key hasPrefix:@"!"];
        NSString *pref = inverted ? [key substringFromIndex:1] : key;
        BOOL state = [pref hasPrefix:@"ox."] ? [NSUserDefaults.standardUserDefaults boolForKey:pref] : getPrefBool(pref);
        toggle.on = inverted ? !state : state;
        if ([key isEqual:@"ox.wifi"]) toggle.enabled = ![NSUserDefaults.standardUserDefaults boolForKey:@"ox.cacheOnly"];
        [toggle addTarget:self action:@selector(changed:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [table deselectRowAtIndexPath:ip animated:YES];
    NSString *key = self.rows[ip.section][ip.row][0];
    if ([key isEqual:@"profile"]) OXChoose(self);
    else if ([key isEqual:@"advanced"]) [self.navigationController pushViewController:[LauncherPreferencesViewController new] animated:YES];
    else if ([key isEqual:@"resolution"]) {
        UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Масштаб рендера" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
        for (NSNumber *value in @[@50,@65,@75,@85,@100]) {
            [sheet addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"%@ %%",value] style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                setPrefFloat(@"video.resolution", value.floatValue);
                [table reloadRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationNone];
            }]];
        }
        [sheet addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
        sheet.popoverPresentationController.sourceView = table;
        sheet.popoverPresentationController.sourceRect = [table rectForRowAtIndexPath:ip];
        [self presentViewController:sheet animated:YES completion:nil];
    }
}
@end
