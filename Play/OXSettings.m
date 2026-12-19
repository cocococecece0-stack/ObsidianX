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
    if ((self = [super initWithNibName:nil bundle:nil])) { self.page = page; self.title = OXText(@"Settings"); }
    return self;
}
- (NSString *)imageName { return @"MenuSettings"; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.pages = @[
        @[OXText(@"Session"),@"play.circle.fill",@[
            @[@"profile",OXText(@"Local player")],@[@"ox.cacheOnly",OXText(@"Cache only")],@[@"ox.wifi",OXText(@"Wi-Fi downloads")],
            @[@"diagnostics",OXText(@"Share diagnostics")],
            @[@"ox.guardSwipe",OXText(@"Guard bottom swipe")],@[@"ox.hud",OXText(@"FPS and heat overlay")],@[@"ox.moveHUD",OXText(@"Drag FPS overlay")],@[@"ox.fullHUD",OXText(@"Expanded overlay")],@[@"ox.opacity",OXText(@"Overlay background"),@[@35,@55,@75,@95]],
            @[@"ox.jank",OXText(@"Peak frame time")],@[@"ox.cpu",OXText(@"Overlay CPU usage")],@[@"ox.trace",OXText(@"Record CSV samples")],@[@"resetHUD",OXText(@"Reset overlay position")],@[@"general.debug_logging",OXText(@"Verbose log")]]],
        @[OXText(@"System"),@"cpu",@[
            @[@"cool",OXText(@"Reduce background load")],@[@"!ox.unpaced",OXText(@"Display sync")],
            @[@"java.auto_ram",OXText(@"Automatic memory")],@[@"java.allocated_memory",OXText(@"Java memory, MiB"),@[@512,@640,@768,@896,@1024,@1280,@1536,@2048]],@[@"workers",OXText(@"Java parallelism")],@[@"ox.background",OXText(@"Chunk threads · 0 auto"),@[@0,@1,@2,@3]],@[@"!ox.legacyWait",OXText(@"GLFW event wait")],@[@"!ox.noStats",OXText(@"Sample CPU threads")],@[@"video.resolution",OXText(@"Resolution, %"),@[@50,@65,@75,@85,@100,@125,@150]],
            @[@"ox.light",OXText(@"Light graphics (optional)")],
            @[@"ox.chunks",OXText(@"Render distance in chunks"),@[@2,@3,@4,@5,@6,@8]],@[@"ox.blend",OXText(@"Biome blending"),@[@0,@1,@2,@3,@5]],@[@"ox.entities",OXText(@"Entity distance, %"),@[@50,@75,@100]],@[@"ox.ao",OXText(@"Smooth lighting")],@[@"renderer",OXText(@"Renderer")],
            @[@"video.silence_other_audio",OXText(@"Stop music")],@[@"video.performance_hud",OXText(@"Metal diagnostics")]]],
        @[OXText(@"Controls"),@"gamecontroller.fill",@[
            @[@"studio",OXText(@"Button layout")],@[@"touch",OXText(@"Control profile")],
            @[@"control.button_scale",OXText(@"Button size"),@[@65,@80,@90,@100,@110,@125,@150,@175,@200]],
            @[@"control.mouse_speed",OXText(@"Cursor speed"),@[@50,@75,@90,@100,@125,@150,@200]],
            @[@"control.press_duration",OXText(@"Long press, ms"),@[@180,@240,@320,@400,@500,@650]],
            @[@"!control.disable_haptics",OXText(@"Haptics")],@[@"control.virtmouse_enable",OXText(@"Virtual mouse")],
            @[@"control.gesture_mouse",OXText(@"Mouse gestures")],@[@"control.gesture_hotbar",OXText(@"Hotbar gestures")],
            @[@"control.slideable_hotbar",OXText(@"Swipe to select item")],@[@"control.gyroscope_enable",OXText(@"Gyroscope")],
            @[@"control.gyroscope_sensitivity",OXText(@"Gyroscope, %"),@[@25,@50,@75,@100,@125,@150,@200]],
            @[@"control.gyroscope_invert_x_axis",OXText(@"Invert X axis")],@[@"control.hardware_hide",OXText(@"Hide controls with gamepad")]]],
        @[OXText(@"Covers"),@"photo.stack",@[
            @[@"ox.black",OXText(@"OLED black")],@[@"ox.mountains",OXText(@"Mountains")],
            @[@"ox.compact",OXText(@"Compact launch")],@[@"ox.island",OXText(@"Islands")],@[@"ox.eclipse",OXText(@"Eclipse")],@[@"ox.sunset",OXText(@"Sunset")],@[@"!ox.hideStats",OXText(@"Memory and heat on Home")]]],
        @[OXText(@"About"),@"info.circle.fill",@[
            @[@"author",@"vadimkapipirka"],@[@"repo",OXText(@"Source and feedback")],
            @[@"info",OXBuildLabel()],@[@"license",OXText(@"Engine and license")]]]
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
    if ([key isEqual:@"video.resolution"]) return OXRenderScale([getPrefObject(key) intValue]);
    return [getPrefObject(key) integerValue];
}
- (NSString *)detail:(NSString *)key {
    if ([key isEqual:@"renderer"]) {
        NSString *renderer=getPrefObject(@"video.renderer") ?: @"auto";
        return [renderer isEqual:@"auto"] ? OXText(@"Auto") : renderer;
    }
    if ([key isEqual:@"profile"]) return BaseAuthenticator.current.authData[@"username"] ?: OXText(@"Select");
    if ([key isEqual:@"license"]) return OXText(@"Open source · GPLv3");
    if ([key isEqual:@"info"]) return @"ARM64   /   Java 8 · 17 · 21 · 25";
    if ([key isEqual:@"author"]) return OXText(@"Author / Telegram");
    if ([key isEqual:@"diagnostics"]) return OXText(@"Errors and last 120 samples. Preview before sharing.");
    if ([key isEqual:@"repo"]) return @"GitHub";
    if ([key isEqual:@"!ox.legacyWait"]) return OXText(@"Lets the CPU idle between events. Compare smoothness after restarting.");
    if ([key isEqual:@"ox.background"]) return OXText(@"Auto uses one chunk worker on 4 GB. Does not override JVM defaults.");
    if ([key isEqual:@"ox.jank"]) return OXText(@"Longest interval between frames in the last second.");
    if ([key isEqual:@"ox.eclipse"]) return OXText(@"Turn off all covers to restore the crystal.");
    if ([key isEqual:@"control.button_scale"]) return OXText(@"Multiplier applied to editor sizes.");
    if ([@[@"ox.blend",@"ox.ao",@"ox.entities",@"ox.chunks"] containsObject:key]) return OXText(@"Applied next launch with light graphics.");
    if ([key isEqual:@"ox.cpu"]) return OXText(@"100% corresponds to one core.");
    if ([key isEqual:@"ox.trace"]) return OXText(@"One sample per second in app files. Enable before launch.");
    if ([key isEqual:@"!ox.noStats"]) return OXText(@"CPU estimate by thread group. Names are discarded.");
    if ([key isEqual:@"studio"]) return OXText(@"Position, resize and adjust opacity for this instance.");
    if ([key isEqual:@"workers"]) {
        int n=OXBudget();
        if (!n) return OXText(@"JVM defaults · no extra background limit");
        return [NSString stringWithFormat:OXText(@"%@ · JVM %d / background %d. Restart to apply."),
             OXInt(@"ox.workers",0)==0?OXText(@"Auto"):OXText(@"Manual"),n,OXChunkBudget(n)];
    }
    if ([key isEqual:@"ox.light"]) return OXText(@"Fast graphics and minimal particles at launch.");
    if ([key isEqual:@"ox.cacheOnly"]) return OXText(@"Skip game downloads. Install the version first.");
    if ([key isEqual:@"ox.guardSwipe"]) return OXText(@"Off allows automatic hiding. On gives the game priority at bottom and right. The indicator may stay visible.");
    if ([key isEqual:@"ox.hud"]) return OXText(@"Taps pass through unless dragging is enabled.");
    if ([key isEqual:@"cool"]) return OXText(@"Uses automatic JVM settings and event waits. Disables Metal diagnostics, CSV, debugging and thread sampling.");
    if ([key isEqual:@"!ox.unpaced"]) return OXText(@"Avoids extra work when rendering faster than the display.");
    if ([key isEqual:@"java.allocated_memory"]) return OXText(@"Manual limit applies only with automatic allocation off.");
    if ([key isEqual:@"java.auto_ram"]) return OXText(@"Reserves room for graphics and iOS when starting Java.");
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
        v.font=[UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightMedium];
        v.text = [NSString stringWithFormat:@"%ld%@",(long)[self value:key], [key isEqual:@"ox.opacity"] || [key isEqual:@"video.resolution"] ? @" %" : @"  ›"];
        v.textColor = OXAccent(); [v sizeToFit]; cell.accessoryView = v;
    } else if ([key containsString:@"."]) {
        UISwitch *s = [UISwitch new]; s.accessibilityIdentifier = key; s.accessibilityLabel = row[1]; s.onTintColor = OXAccent();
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
        c.secondaryTextProperties.font=[UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightRegular];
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
        self.title=OXText(@"Profile applied"); return;
    }
    if ([key isEqual:@"diagnostics"]) { OXShareDiagnostics(self,table); return; }
    if ([key isEqual:@"profile"]) { OXChoose(self); return; }

    if ([key isEqual:@"studio"]) { OXPush(self,[OXStudio new]); return; }

    if ([key isEqual:@"resetHUD"]) {
        for (NSString *k in @[@"ox.hudX",@"ox.hudY"]) [NSUserDefaults.standardUserDefaults removeObjectForKey:k];
        self.title=OXText(@"Position reset"); return;
    }
    NSDictionary *links = @{@"author":@"https://t.me/vadimkapipirka",@"repo":@"https://github.com/cocococecece0-stack/ObsidianX",@"license":@"https://github.com/cocococecece0-stack/ObsidianX/blob/main/THIRD_PARTY.md"};
    if (links[key]) { [UIApplication.sharedApplication openURL:[NSURL URLWithString:links[key]] options:@{} completionHandler:nil]; return; }
    NSArray *values = row.count == 3 ? row[2] : nil;
    if ([key isEqual:@"renderer"]) values = getRendererNames(NO);
    if ([key isEqual:@"workers"]) values = @[OXText(@"Auto by memory"),OXText(@"JVM default"),@"2 CPU",@"3 CPU",@"4 CPU"];
    if ([key isEqual:@"touch"]) values = @[OXText(@"Precise touch"),OXText(@"Standard"),OXText(@"Large buttons")];
    if (!values.count) return;
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:row[1] message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [values enumerateObjectsUsingBlock:^(id v, NSUInteger i, BOOL *stop) {
        [menu addAction:[UIAlertAction actionWithTitle:([[v description].lowercaseString isEqual:@"auto"] ? OXText(@"Auto") : [v description]) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            if ([key isEqual:@"workers"]) {
                OXSet(@"ox.workers",i);
            } else if ([key isEqual:@"touch"]) {
                setPrefFloat(@"control.button_scale", [(@[@80,@100,@125])[i] floatValue]);
                setPrefFloat(@"control.mouse_speed", [(@[@65,@100,@85])[i] floatValue]);
                setPrefFloat(@"control.press_duration", [(@[@240,@400,@450])[i] floatValue]);
            } else if ([key isEqual:@"renderer"]) setPrefObject(@"video.renderer",getRendererKeys(NO)[i]);
            else if ([key hasPrefix:@"ox."]) OXSet(key,[v integerValue]);
            else {
                if ([key isEqual:@"video.resolution"]) OXSet(@"ox.manualScale",1);
                setPrefFloat(key,[v floatValue]);
            }
            [self apply];
        }]];
    }];
    [menu addAction:[UIAlertAction actionWithTitle:OXText(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    menu.popoverPresentationController.sourceView = table;
    menu.popoverPresentationController.sourceRect = [table rectForRowAtIndexPath:ip];
    [self presentViewController:menu animated:YES completion:nil];
}
@end
