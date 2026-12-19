// SPDX-License-Identifier: GPL-3.0-only
#import "OXStudio.h"
#import "OXTheme.h"
#import "PLProfiles.h"
#import "LauncherPreferences.h"
#import "utils.h"

static NSArray *OXKeys(void) {
    return @[@[OXText(@"Jump"),@32],@[OXText(@"Attack"),@(-3)],@[OXText(@"Block"),@(-4)],@[OXText(@"Sneak"),@340],
        @[OXText(@"Sprint"),@341],@[OXText(@"Inventory"),@69],@[OXText(@"Chat"),@84],@[OXText(@"Drop"),@81],@[OXText(@"Swap"),@70],
        @[OXText(@"Camera"),@294],@[@"F3",@292],@[@"Esc",@256],@[OXText(@"Enter"),@257],@[OXText(@"Keys"),@(-1)],
        @[OXText(@"Mouse"),@(-5)],@[@"↑",@87],@[@"←",@65],@[@"↓",@83],@[@"→",@68],@[OXText(@"Menu"),@(-9)]];
}
static NSDictionary *OXPad(NSInteger key, CGFloat x, CGFloat y, CGFloat size) {
    return @{@"key":@(key),@"x":@(x),@"y":@(y),@"size":@(size),@"alpha":@.78};
}
static NSArray *OXPadDefaults(void) {
    return @[OXPad(15,.125,.63,44),OXPad(16,.048,.80,44),OXPad(17,.125,.80,44),OXPad(18,.202,.80,44),
        OXPad(3,.125,.97,42),OXPad(4,.045,.44,44),OXPad(0,.97,.96,80),OXPad(1,.815,.69,68),
        OXPad(2,.96,.53,66),OXPad(5,.71,.86,43),OXPad(19,.016,.03,44),OXPad(11,.984,.03,43),
        OXPad(13,.092,.03,44),OXPad(14,.17,.03,44),OXPad(6,.902,.03,43)];
}
static NSString *OXLayoutPath(NSString *name) {
    if (!getenv("AME_HOME") || ![name hasPrefix:@"OX-"] || ![name hasSuffix:@".json"] ||
        ![name isEqual:name.lastPathComponent]) return nil;
    return [[@(getenv("AME_HOME")) stringByAppendingPathComponent:@"controlmap"] stringByAppendingPathComponent:name];
}
static BOOL OXValidPads(id list) {
    if (![list isKindOfClass:NSArray.class] || ![list count] || [list count]>40) return NO;
    BOOL menu = NO;
    for (NSDictionary *p in list) {
        if (![p isKindOfClass:NSDictionary.class]) return NO;
        for (NSString *key in @[@"x",@"y",@"size",@"alpha",@"key"]) if (![p[key] isKindOfClass:NSNumber.class]) return NO;
        if ([p[@"key"] unsignedIntegerValue]>=OXKeys().count || [p[@"size"] doubleValue]<32 || [p[@"size"] doubleValue]>240) return NO;
        for (NSString *key in @[@"x",@"y",@"alpha"]) if ([p[key] doubleValue]<0 || [p[key] doubleValue]>1) return NO;
        if (p[@"height"] && (![p[@"height"] isKindOfClass:NSNumber.class] || [p[@"height"] doubleValue]<32 || [p[@"height"] doubleValue]>240)) return NO;
        if (p[@"angle"] && (![p[@"angle"] isKindOfClass:NSNumber.class] || fabs([p[@"angle"] doubleValue])>180)) return NO;
        if (p[@"caption"] && (![p[@"caption"] isKindOfClass:NSString.class] || [p[@"caption"] length]>32)) return NO;
        if (p[@"shape"] && ![(@[@"circle",@"rounded",@"rectangle",@"polygon"]) containsObject:p[@"shape"]]) return NO;
        for (NSString *key in @[@"sequence",@"haptic"]) if (p[key] && ![p[key] isKindOfClass:NSNumber.class]) return NO;
        for (NSString *k in @[@"panel",@"tint",@"panelX",@"panelY",@"cooldown"]) if (p[k] && ![p[k] isKindOfClass:NSNumber.class]) return NO;
        if ([p[@"tint"] unsignedIntegerValue]>3 || (p[@"icon"] && ![@[@"",@"⌂",@"⚡",@"★",@"⚔",@"↩"] containsObject:p[@"icon"]])) return NO;
        if (p[@"command"] && (![p[@"command"] isKindOfClass:NSString.class] || [p[@"key"] intValue]==19 || p[@"codes"] ||
            ![[NSPredicate predicateWithFormat:@"SELF MATCHES %@",@"^/(rtp|spawn|home|back|help|tp [A-Za-z0-9_]{1,16})$"] evaluateWithObject:p[@"command"]])) return NO;
        if (p[@"codes"]) {
            if (![p[@"codes"] isKindOfClass:NSArray.class] || ![p[@"codes"] count] || [p[@"codes"] count]>4 || [p[@"key"] intValue]==19) return NO;
            for (NSNumber *code in p[@"codes"]) if (![code isKindOfClass:NSNumber.class] || code.intValue<32 || code.intValue>348) return NO;
        }
        menu |= [p[@"key"] integerValue]==19;
    }
    return menu;
}
static NSDictionary *OXControls(NSArray *pads) {
    NSMutableArray *buttons = [NSMutableArray array];
    for (NSDictionary *p in pads) {
        NSArray *action = OXKeys()[[p[@"key"] integerValue]];
        NSInteger code = [action[1] integerValue];
        NSMutableArray *keys=[(p[@"codes"] ?: @[action[1]]) mutableCopy];
        BOOL sequence=p[@"codes"] && [p[@"sequence"] boolValue];
        if (sequence || p[@"command"]) [keys removeAllObjects];
        while (keys.count<4) [keys addObject:@0];
        if (p[@"codes"] || p[@"command"]) code=0;
        NSString *title=p[@"caption"];
        if (!title.length && [p[@"codes"] count]) {
            NSMutableArray *names=[NSMutableArray array];
            for (NSNumber *code in p[@"codes"]) {
                int n=code.intValue;
                NSString *label=(@{@32:OXText(@"Space"),@256:@"Esc",@257:@"Enter",@258:@"Tab",@340:@"Shift",@341:@"Ctrl",@342:@"Alt"})[code];
                if ((n>=65 && n<=90)||(n>=48 && n<=57)) label=[NSString stringWithFormat:@"%c",n];
                if (n>=290 && n<=314) label=[NSString stringWithFormat:@"F%d",n-289];
                [names addObject:label ?: [NSString stringWithFormat:@"Key %d",n]];
            }
            title=[names componentsJoinedByString:sequence ? @"→" : @"+"];
        }
        if (!title.length) title=action[0];
        if (p[@"command"] && ![p[@"caption"] length]) title=p[@"command"];
        if ([p[@"icon"] length]) title=(p[@"command"] || [p[@"caption"] length]) ? [NSString stringWithFormat:@"%@ %@",p[@"icon"],title] : p[@"icon"];
        NSString *shape=p[@"shape"] ?: @"rounded";
        NSNumber *radius=[shape isEqual:@"circle"] ? @100 : ([shape isEqual:@"rounded"] ? @60 : @0);
        [buttons addObject:@{@"name":title,@"keycodes":keys,
            @"oxSequence":sequence?p[@"codes"]:@[],@"oxHaptic":p[@"haptic"] ?: @YES,
            @"oxAngle":p[@"angle"] ?: @0,@"oxHex":@([shape isEqual:@"polygon"]),
            @"dynamicX":[NSString stringWithFormat:@"%.6f * (${screen_width} - ${width})",[p[@"x"] doubleValue]],
            @"dynamicY":[NSString stringWithFormat:@"%.6f * (${screen_height} - ${height})",[p[@"y"] doubleValue]],
            @"width":p[@"size"],@"height":[shape isEqual:@"rectangle"] ? (p[@"height"] ?: p[@"size"]) : p[@"size"],@"opacity":p[@"alpha"],@"cornerRadius":radius,
            @"oxCommand":p[@"command"] ?: @"",@"oxCooldown":p[@"cooldown"] ?: @1,
            @"bgColor":(@[@(0x991b102a),@(0x997c3aed),@(0x99e11d48),@(0x99c026d3)])[[p[@"tint"] unsignedIntegerValue]],@"strokeColor":@(0xa3c39cff),@"strokeWidth":@1,
            @"displayInGame":@YES,@"displayInMenu":@(code==256||code<0||code==257),
            @"isToggle":@(code==340||code==341),@"isSwipeable":@(code==65||code==87||code==83||code==68),@"passThruEnabled":@NO}];
    }
    return @{@"version":@8,@"scaledAt":@100,@"mControlDataList":buttons,
             @"mDrawerDataList":@[],@"mJoystickDataList":@[],@"oxPads":pads};
}
NSDictionary *OXReadPads(BOOL reset) {
    NSString *file=OXLayoutPath([PLProfiles resolveKeyForCurrentProfile:@"defaultTouchCtrl"]);
    NSArray *pads=(!reset && file) ? parseJSONFromFile(file)[@"oxPads"] : nil;
    NSMutableArray *labels=[NSMutableArray array];
    for (NSArray *pair in OXKeys()) [labels addObject:pair[0]];
    return @{@"scale":@(getPrefFloat(@"control.button_scale")/100.0),@"labels":labels,@"pads":[NSJSONSerialization dataWithJSONObject:OXValidPads(pads)?pads:OXPadDefaults() options:0 error:nil]};
}
static NSDictionary *hardware;
void OXLoadHardware(void) {
    hardware = nil;
    NSString *file = OXLayoutPath([PLProfiles resolveKeyForCurrentProfile:@"defaultTouchCtrl"]);
    NSArray *pads = file ? parseJSONFromFile(file)[@"oxPads"] : nil;
    if (!OXValidPads(pads)) return;
    for (NSDictionary *pad in pads) {
        if ([pad[@"key"] intValue]==19 && [pad[@"hardware"] isKindOfClass:NSDictionary.class]) {
            hardware = [pad[@"hardware"] copy];
            break;
        }
    }
}
static int OXBinding(NSString *key) {
    id value=hardware[key];
    return [value isKindOfClass:NSNumber.class] ? [value intValue] : 0;
}
int OXMapped(char kind,int button) {
    if (!hardware.count) return 0;
    int v=OXBinding([NSString stringWithFormat:@"%c%d",kind,button]);
    return ((v>=32 && v<=348) || (v>=-3 && v<=-1)) ? v : 0;
}
static float OXComponent(int mode,float x,float y,float fallback) {
    switch (mode) { case 1:return x; case -1:return -x; case 2:return y; case -2:return -y; default:return fallback; }
}
void OXAxes(int side,float *x,float *y) {
    if (!hardware.count) return;
    float a=*x,b=*y;
    if (side<2) {
        float d=fminf(.5f,fmaxf(0,OXBinding(side ? @"R" : @"L")*.01f));
        float length=hypotf(a,b);
        float scale=length<=d ? 0 : (length-d)/(length*(1-d));
        a*=scale; b*=scale;
    }
    *x=OXComponent(OXBinding(side==0 ? @"LX" : side==1 ? @"RX" : @"MX"),a,b,a);
    *y=OXComponent(OXBinding(side==0 ? @"LY" : side==1 ? @"RY" : @"MY"),a,b,b);
}
BOOL OXSwapSticks(void) { return OXBinding(@"swap")==1; }

NSString *OXWritePads(NSData *json) {
    NSArray *pads=json ? [NSJSONSerialization JSONObjectWithData:json options:0 error:nil] : nil;
    if (!OXValidPads(pads)) return OXText(@"Keep a Menu button. Up to 40 buttons.");
    PLProfiles *p=PLProfiles.current;
    if (!p.selectedProfile || !p.selectedProfileName) return OXText(@"Select instance");
    NSString *name=[NSString stringWithFormat:@"OX-%@.json",NSUUID.UUID.UUIDString];
    NSString *path=OXLayoutPath(name);
    NSError *err=nil;
    NSFileManager *fm=NSFileManager.defaultManager;
    NSData *data=[NSJSONSerialization dataWithJSONObject:OXControls(pads) options:0 error:&err];
    if (!path || !data || ![fm createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:&err] ||
        ![data writeToFile:path options:NSDataWritingAtomic error:&err]) return err.localizedDescription ?: OXText(@"Write failed");
    NSMutableDictionary *copy=[p.selectedProfile mutableCopy];
    copy[@"oxPreviousControl"]=copy[@"defaultTouchCtrl"] ?: @"";
    copy[@"defaultTouchCtrl"]=name;
    extern NSString *OXCommitProfile(NSDictionary *);
    NSString *failure=OXCommitProfile(copy);
    if (failure) [fm removeItemAtPath:path error:nil];
    return failure;
}

@interface OXStudio ()
@property(nonatomic,strong) UIView *canvas;
@property(nonatomic,strong) UIScrollView *inspector;
@property(nonatomic,strong) NSMutableArray *pads, *undo;
@property(nonatomic,strong) UILabel *sizeText,*alphaText;
@property(nonatomic,strong) UISlider *scale,*opacity;
@property(nonatomic,strong) UIButton *action;
@property(nonatomic) NSInteger selected;
@property(nonatomic) CGFloat factor, pinchStart;
@property(nonatomic) BOOL snap;
@property(nonatomic,strong) CAShapeLayer *grid;
@property(nonatomic,strong) UILabel *overlap;
@end
@implementation OXStudio
- (UIButton *)tool:(NSString *)label at:(CGFloat)y action:(SEL)sel {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.frame = CGRectMake(0,y,204,40);
    OXPaint(button,OXPanelFace);
    button.tintColor = UIColor.whiteColor;
    button.layer.cornerRadius = 0;
    [button setTitle:label forState:0];
    [button addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    [self.inspector addSubview:button];
    return button;
}
- (UISlider *)slider:(CGFloat)y low:(CGFloat)low high:(CGFloat)high {
    UISlider *s = [[UISlider alloc] initWithFrame:CGRectMake(6,y,190,34)];
    s.minimumValue = low; s.maximumValue = high;
    s.minimumTrackTintColor = OXAccent();
    [s addTarget:self action:@selector(checkpoint) forControlEvents:UIControlEventTouchDown];
    [s addTarget:self action:@selector(adjust) forControlEvents:UIControlEventValueChanged];
    [self.inspector addSubview:s];
    return s;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    OXStyle(self);
    self.title = OXText(@"Studio");
    self.navigationItem.titleView=nil;
    self.navigationItem.rightBarButtonItems = @[
        [[UIBarButtonItem alloc] initWithTitle:OXText(@"Apply") style:UIBarButtonItemStyleDone target:self action:@selector(saveLayout)],
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(add)],
        [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.up.left.and.arrow.down.right"] style:UIBarButtonItemStylePlain target:self action:@selector(focusCanvas)],
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemUndo target:self action:@selector(revert)]];
    self.canvas = [UIView new];
    self.canvas.clipsToBounds = YES;
    self.canvas.layer.cornerRadius = 18;
    self.canvas.backgroundColor = OXRGB(0x100e1a);
    self.grid=[CAShapeLayer layer]; self.grid.strokeColor=[UIColor.whiteColor colorWithAlphaComponent:.12].CGColor;
    self.grid.lineWidth=.5; self.grid.fillColor=nil;
    [self.canvas.layer addSublayer:self.grid];
    [self.canvas addGestureRecognizer:[[UIPinchGestureRecognizer alloc] initWithTarget:self action:@selector(pinch:)]];
    self.snap=OXInt(@"ox.snap",0);
    [self.view addSubview:self.canvas];
    self.inspector = [UIScrollView new];
    [self.view addSubview:self.inspector];
    self.inspector.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
    self.inspector.contentSize = CGSizeMake(204,510);
    self.inspector.backgroundColor=[OXPanel() colorWithAlphaComponent:.42];
    self.inspector.layer.cornerRadius=15;
    self.overlap=[[UILabel alloc] initWithFrame:CGRectMake(3,155,198,24)];
    self.overlap.textAlignment=NSTextAlignmentCenter;
    self.overlap.font=[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    [self.inspector addSubview:self.overlap];
    self.action = [self tool:OXText(@"Action") at:0 action:@selector(assignKey)];
    self.sizeText = [[UILabel alloc] initWithFrame:CGRectMake(6,47,190,20)];
    self.alphaText = [[UILabel alloc] initWithFrame:CGRectMake(6,106,190,20)];
    for (UILabel *label in @[self.sizeText,self.alphaText]) {
        label.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightMedium];
        label.textColor = UIColor.whiteColor; [self.inspector addSubview:label];
    }
    self.scale = [self slider:68 low:32 high:150];
    self.opacity = [self slider:128 low:.25 high:1];
    [self tool:self.snap?OXText(@"Grid · 8 pt"):OXText(@"Grid · free") at:183 action:@selector(toggleSnap:)];
    [self tool:OXText(@"Mirror for left hand") at:229 action:@selector(mirror)];
    [self tool:OXText(@"Remove button") at:275 action:@selector(remove)];
    [self tool:OXText(@"Start over") at:321 action:@selector(reset)];
    [self tool:OXText(@"Restore previous") at:367 action:@selector(previous)];
    [self tool:OXText(@"Enlarge all by 15%") at:413 action:@selector(enlarge)];
    [self tool:OXText(@"Shrink all by 15%") at:459 action:@selector(shrink)];
    NSString *file = OXLayoutPath([PLProfiles resolveKeyForCurrentProfile:@"defaultTouchCtrl"]);
    NSDictionary *layout = file ? parseJSONFromFile(file) : nil;
    self.pads = [(OXValidPads(layout[@"oxPads"]) ? layout[@"oxPads"] : OXPadDefaults()) mutableCopy];
    self.undo = [NSMutableArray array]; self.selected = MIN(6,self.pads.count-1);
    [self build];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect rect = CGRectInset(self.view.safeAreaLayoutGuide.layoutFrame,12,6);
    CGFloat w = MAX(1,rect.size.width-(self.inspector.hidden ? 0 : 218)), h = rect.size.height;
    CGSize screen = self.view.bounds.size;
    self.factor = MIN(w/MAX(1,screen.width),h/MAX(1,screen.height));
    CGSize size = CGSizeMake(screen.width*self.factor,screen.height*self.factor);
    self.canvas.frame = CGRectMake(rect.origin.x+(w-size.width)/2,CGRectGetMidY(rect)-size.height/2,size.width,size.height);
    self.inspector.frame = CGRectMake(CGRectGetMaxX(rect)-204,rect.origin.y,204,h);
    self.grid.frame=self.canvas.bounds;
    UIBezierPath *path=[UIBezierPath bezierPath];
    CGFloat step=MAX(8,32*self.factor);
    for (CGFloat x=0;x<size.width;x+=step) { [path moveToPoint:CGPointMake(x,0)]; [path addLineToPoint:CGPointMake(x,size.height)]; }
    for (CGFloat y=0;y<size.height;y+=step) { [path moveToPoint:CGPointMake(0,y)]; [path addLineToPoint:CGPointMake(size.width,y)]; }
    self.grid.path=path.CGPath;
    [self paint];
}
- (void)focusCanvas {
    self.inspector.hidden=!self.inspector.hidden;
    self.title=self.inspector.hidden?OXText(@"Scale"):OXText(@"Studio");
    [self.view setNeedsLayout];
}
- (void)pinch:(UIPinchGestureRecognizer *)sender {
    if (sender.state==UIGestureRecognizerStateBegan) { [self checkpoint]; self.pinchStart=self.scale.value; }
    if (sender.state==UIGestureRecognizerStateChanged) {
        self.scale.value=MIN(150,MAX(32,self.pinchStart*sender.scale)); [self adjust];
    }
}
- (void)toggleSnap:(UIButton *)b {
    self.snap=!self.snap; OXSet(@"ox.snap",self.snap);
    [b setTitle:self.snap?OXText(@"Grid · 8 pt"):OXText(@"Grid · free") forState:0];
}
- (void)checkpoint {
    if (self.undo.count==30) [self.undo removeObjectAtIndex:0];
    [self.undo addObject:[self.pads copy]];
}
- (void)revert {
    if (!self.undo.count) return;
    self.pads = [self.undo.lastObject mutableCopy]; [self.undo removeLastObject];
    self.selected = MIN(self.selected,self.pads.count-1); [self build];
}
- (void)reset { [self checkpoint]; self.pads = [OXPadDefaults() mutableCopy]; self.selected=6; [self build]; }
- (void)build {
    for (UIView *item in self.canvas.subviews) [item removeFromSuperview];
    // Keep a high contrast board instead of decoding a wallpaper after every edit.
    for (NSInteger i=0;i<self.pads.count;i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom]; b.tag = i;
        b.titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
        b.titleLabel.adjustsFontSizeToFitWidth = YES; b.titleLabel.minimumScaleFactor = .48; b.titleLabel.lineBreakMode = NSLineBreakByClipping;
        b.contentEdgeInsets = UIEdgeInsetsMake(0,3,0,3);
        [b addTarget:self action:@selector(selectPad:) forControlEvents:UIControlEventTouchUpInside];
        [b addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(move:)]];
        [self.canvas addSubview:b];
    }
    [self refresh]; [self paint];
}
- (void)paint {
    CGSize size = self.canvas.bounds.size;
    for (UIButton *b in self.canvas.subviews) {
        if (![b isKindOfClass:UIButton.class]) continue;
        NSDictionary *p = self.pads[b.tag];
        CGFloat d = [p[@"size"] doubleValue]*self.factor*(getPrefFloat(@"control.button_scale") ?: 100)/100.;
        b.frame = CGRectMake([p[@"x"] doubleValue]*(size.width-d),[p[@"y"] doubleValue]*(size.height-d),d,d);
        b.layer.cornerRadius = d*.35;
        BOOL chosen = b.tag==self.selected;
        b.layer.borderWidth = chosen?2:1;
        b.layer.borderColor = (chosen ? UIColor.whiteColor : OXAccent()).CGColor;
        b.backgroundColor = chosen ? OXRGB(0xde244c) : OXRGB(0x302543);
        b.alpha = chosen?1:MAX(.55,[p[@"alpha"] doubleValue]);
        b.tintColor=UIColor.whiteColor;
        NSInteger action=[p[@"key"] integerValue];
        NSDictionary *icons=@{@0:@"arrow.up",@1:@"hand.tap.fill",@2:@"cube.fill",@3:@"arrow.down.to.line",@4:@"bolt.fill",@5:@"bag.fill",@6:@"message.fill",@13:@"keyboard",@14:@"cursorarrow",@19:@"line.3.horizontal"};
        NSString *symbol=icons[@(action)];
        b.accessibilityLabel=OXKeys()[action][0];
        UIImage *icon=symbol?[UIImage systemImageNamed:symbol]:nil;
        [b setImage:icon forState:0]; b.tintColor=UIColor.whiteColor;
        [b setTitle:icon?nil:b.accessibilityLabel forState:0];
    }
    CGRect selected=CGRectNull;
    for (UIView *v in self.canvas.subviews) if(v.tag==self.selected) selected=v.frame;
    NSInteger hits=0;
    for (UIView *v in self.canvas.subviews) if(v.tag!=self.selected && CGRectIntersectsRect(CGRectInset(selected,2,2),v.frame)) hits++;
    self.overlap.text=hits?[NSString stringWithFormat:OXText(@"Overlaps · %ld"),(long)hits]:OXText(@"Free position");
    self.overlap.textColor=hits?OXRGB(0xff997d):OXRGB(0x8ce2ce);
}
- (void)refresh {
    NSDictionary *p = self.pads[self.selected];
    self.scale.value = [p[@"size"] floatValue]; self.opacity.value = [p[@"alpha"] floatValue];
    [self.action setTitle:[OXKeys()[[p[@"key"] integerValue]][0] stringByAppendingString:@"   ⌄"] forState:0];
    self.sizeText.text = [NSString stringWithFormat:@"%.0f pt   ×   %.0f %%",self.scale.value,getPrefFloat(@"control.button_scale") ?: 100];
    self.alphaText.text = [NSString stringWithFormat:OXText(@"Opacity %.0f %%"),self.opacity.value*100];
}
- (void)selectPad:(UIButton *)b { self.selected=b.tag; [self.canvas bringSubviewToFront:b]; [self refresh]; [self paint]; }
- (void)move:(UIPanGestureRecognizer *)g {
    if (g.state==UIGestureRecognizerStateBegan) { [self checkpoint]; [self selectPad:(UIButton *)g.view]; }
    CGPoint delta = [g translationInView:self.canvas];
    [g setTranslation:CGPointZero inView:self.canvas];
    NSMutableDictionary *p = [self.pads[self.selected] mutableCopy];
    p[@"x"] = @(MIN(1,MAX(0,[p[@"x"] doubleValue]+delta.x/MAX(1,self.canvas.bounds.size.width-g.view.bounds.size.width))));
    p[@"y"] = @(MIN(1,MAX(0,[p[@"y"] doubleValue]+delta.y/MAX(1,self.canvas.bounds.size.height-g.view.bounds.size.height))));
    if (self.snap && g.state==UIGestureRecognizerStateEnded && self.factor>0) {
        CGFloat dx=MAX(1,(self.canvas.bounds.size.width-g.view.bounds.size.width)/self.factor);
        CGFloat dy=MAX(1,(self.canvas.bounds.size.height-g.view.bounds.size.height)/self.factor);
        p[@"x"]=@(MIN(1,round([p[@"x"] doubleValue]*dx/8)*8/dx));
        p[@"y"]=@(MIN(1,round([p[@"y"] doubleValue]*dy/8)*8/dy));
    }
    self.pads[self.selected]=p; [self paint];
}
- (void)adjust {
    NSMutableDictionary *p = [self.pads[self.selected] mutableCopy];
    p[@"size"]=@(round(self.scale.value)); p[@"alpha"]=@(self.opacity.value);
    self.pads[self.selected]=p; [self refresh]; [self paint];
}
- (void)resizeAll:(CGFloat)multiplier {
    [self checkpoint];
    for (NSInteger i=0;i<self.pads.count;i++) {
        NSMutableDictionary *p=[self.pads[i] mutableCopy];
        p[@"size"]=@(MIN(150,MAX(32,round([p[@"size"] doubleValue]*multiplier))));
        self.pads[i]=p;
    }
    [self refresh]; [self paint];
}
- (void)enlarge { [self resizeAll:1.15]; }
- (void)shrink { [self resizeAll:.85]; }
- (void)mirror {
    [self checkpoint];
    for (NSUInteger i=0;i<self.pads.count;i++) {
        NSMutableDictionary *p=[self.pads[i] mutableCopy]; p[@"x"]=@(1-[p[@"x"] doubleValue]); self.pads[i]=p;
    }
    [self paint];
}
- (void)notice:(NSString *)text {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:OXText(@"Controls") message:text preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
- (BOOL)protectedKey {
    if ([self.pads[self.selected][@"key"] integerValue]!=19) return NO;
    [self notice:OXText(@"Menu is needed to exit. You can move it.")];
    return YES;
}
- (void)remove {
    if ([self protectedKey]) return;
    [self checkpoint]; [self.pads removeObjectAtIndex:self.selected]; self.selected=0; [self build];
}
- (void)assignKey { if (![self protectedKey]) [self pick:NO]; }
- (void)add { if (self.pads.count<40) [self pick:YES]; else [self notice:OXText(@"40 button limit reached.")]; }
- (void)pick:(BOOL)add {
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:OXText(@"Action") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSInteger i=0;i<OXKeys().count-1;i++) {
        [menu addAction:[UIAlertAction actionWithTitle:OXKeys()[i][0] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
            [self checkpoint];
            if (add) { self.selected=self.pads.count; [self.pads addObject:OXPad(i,.5,.5,52)]; }
            else { NSMutableDictionary *p=[self.pads[self.selected] mutableCopy]; p[@"key"]=@(i); self.pads[self.selected]=p; }
            [self build];
        }]];
    }
    [menu addAction:[UIAlertAction actionWithTitle:OXText(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    menu.popoverPresentationController.sourceView=self.action;
    menu.popoverPresentationController.sourceRect=self.action.bounds;
    [self presentViewController:menu animated:YES completion:nil];
}
- (BOOL)activate:(NSString *)name previous:(NSString *)old {
    PLProfiles *profiles = PLProfiles.current;
    NSMutableDictionary *root = [profiles.profileDict mutableCopy];
    NSMutableDictionary *items = [profiles.profiles mutableCopy];
    NSMutableDictionary *p = [profiles.selectedProfile mutableCopy];
    if (!p || !profiles.selectedProfileName) return NO;
    if (name.length) p[@"defaultTouchCtrl"]=name; else [p removeObjectForKey:@"defaultTouchCtrl"];
    p[@"oxPreviousControl"]=old ?: @"";
    items[profiles.selectedProfileName]=p;
    root[@"profiles"]=items;
    NSError *error=saveJSONToFile(root,profiles.profilePath);
    if (error) { [self notice:error.localizedDescription]; return NO; }
    profiles.profileDict=root;
    return YES;
}
- (void)previous {
    NSDictionary *p=PLProfiles.current.selectedProfile;
    if (!OXLayoutPath(p[@"defaultTouchCtrl"])) { [self notice:OXText(@"Default layout in use.")]; return; }
    if ([self activate:p[@"oxPreviousControl"] previous:p[@"defaultTouchCtrl"]])
        [self.navigationController popViewControllerAnimated:YES];
}
- (void)saveLayout {
    NSMutableDictionary *p=PLProfiles.current.selectedProfile;
    if (!p || !OXValidPads(self.pads)) { [self notice:OXText(@"Select a profile and check the buttons.")]; return; }
    NSString *old=p[@"defaultTouchCtrl"];
    NSString *name=[NSString stringWithFormat:@"OX-%@.json",NSUUID.UUID.UUIDString];
    NSString *path=OXLayoutPath(name);
    NSError *err=nil;
    NSDictionary *doc=OXControls(self.pads);
    NSData *data=[NSJSONSerialization dataWithJSONObject:doc options:0 error:&err];
    if (!path || !data || ![NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:&err] ||
        ![data writeToFile:path options:NSDataWritingAtomic error:&err]) { [self notice:err.localizedDescription ?: OXText(@"Could not save.")]; return; }
    if ([self activate:name previous:old]) [self.navigationController popViewControllerAnimated:YES];
}
@end

void OXRunMacro(NSString *command,double cooldown) {
    if (!OXInt(@"ox.sendCommand",0) || OXInt(@"ox.streamer",0)) return;
    static NSMutableDictionary *until;
    if (!until) until=[NSMutableDictionary new];
    double now=NSProcessInfo.processInfo.systemUptime;
    if ([until[command] doubleValue]>now) return;
    until[command]=@(now+MIN(60,MAX(.5,cooldown)));
    [NSNotificationCenter.defaultCenter postNotificationName:@"OXQuickCommand" object:command];
}

@interface OXCommandBar:UIStackView
@property(nonatomic,copy) NSString *file;
@property(nonatomic,copy) NSDictionary *commands;
@property(nonatomic) CGPoint fraction;
@end
@implementation OXCommandBar
- (void)place {
    CGRect box=UIEdgeInsetsInsetRect(self.superview.bounds,self.superview.safeAreaInsets);
    CGFloat width=42;
    for (UIView *v in self.arrangedSubviews) if (!v.hidden && v!=self.arrangedSubviews.firstObject) width+=72;
    width=MIN(width,box.size.width);
    self.frame=CGRectMake(box.origin.x+MAX(0,box.size.width-width)*self.fraction.x,box.origin.y+MAX(0,box.size.height-38)*self.fraction.y,width,38);
}
- (void)tap:(UIButton *)button {
    if (button==self.arrangedSubviews.firstObject) {
        for (UIView *v in self.arrangedSubviews) if (v!=button) v.hidden=!v.hidden;
        [self place];return;
    }
    NSString *key=button.currentTitle;
    OXRunMacro(key,[self.commands[key] doubleValue]);
}
- (void)drag:(UIPanGestureRecognizer *)pan {
    CGPoint d=[pan translationInView:self.superview];
    [pan setTranslation:CGPointZero inView:self.superview];
    CGRect b=UIEdgeInsetsInsetRect(self.superview.bounds,self.superview.safeAreaInsets);
    self.fraction=CGPointMake(MIN(1,MAX(0,self.fraction.x+d.x/MAX(1,b.size.width-self.bounds.size.width))),
        MIN(1,MAX(0,self.fraction.y+d.y/MAX(1,b.size.height-38))));
    [self place];
    if (pan.state!=UIGestureRecognizerStateEnded) return;
    NSMutableDictionary *layout=[parseJSONFromFile(self.file) mutableCopy];
    NSMutableArray *pads=[layout[@"oxPads"] mutableCopy];
    if (!OXValidPads(pads)) return;
    for (NSUInteger i=0;i<pads.count;i++) {
        NSMutableDictionary *item=[pads[i] mutableCopy];
        if ([item[@"key"] intValue]!=19) continue;
        item[@"panelX"]=@(self.fraction.x);item[@"panelY"]=@(self.fraction.y);
        pads[i]=item;layout[@"oxPads"]=pads;
        [[NSJSONSerialization dataWithJSONObject:layout options:0 error:nil] writeToFile:self.file atomically:YES];break;
    }
}
@end
void OXAttachCommands(UIView *host) {
    if (!OXInt(@"ox.sendCommand",0) || OXInt(@"ox.streamer",0)) return;
    NSString *file=OXLayoutPath([PLProfiles resolveKeyForCurrentProfile:@"defaultTouchCtrl"]);
    NSArray *pads=file ? parseJSONFromFile(file)[@"oxPads"] : nil;
    if (!OXValidPads(pads)) return;
    NSDictionary *menu=nil;
    NSMutableDictionary *commands=[@{@"/home":@1,@"/spawn":@1,@"/back":@1} mutableCopy];
    for (NSDictionary *pad in pads) {
        if ([pad[@"key"] intValue]==19 && [pad[@"panel"] boolValue]) menu=pad;
        if (pad[@"command"]) commands[pad[@"command"]]=pad[@"cooldown"] ?: @1;
    }
    if (!menu) return;
    OXCommandBar *bar=[OXCommandBar new]; bar.file=file; bar.commands=commands;
    bar.fraction=CGPointMake([menu[@"panelX"] doubleValue],[menu[@"panelY"] doubleValue]);
    bar.backgroundColor=[UIColor colorWithRed:.11 green:.08 blue:.18 alpha:.85]; bar.layer.cornerRadius=10;
    NSArray *names=[@[@"⌘"] arrayByAddingObjectsFromArray:[commands.allKeys sortedArrayUsingSelector:@selector(compare:)]];
    for (NSString *name in names) {
        UIButton *key=[UIButton buttonWithType:UIButtonTypeSystem];
        key.tintColor=UIColor.whiteColor;key.titleLabel.adjustsFontSizeToFitWidth=YES;
        key.titleLabel.font=[UIFont boldSystemFontOfSize:12];
        [key setTitle:name forState:UIControlStateNormal];
        [key addTarget:bar action:@selector(tap:) forControlEvents:UIControlEventTouchUpInside];
        key.hidden=bar.arrangedSubviews.count>0;
        [bar addArrangedSubview:key];
        if (bar.arrangedSubviews.count>=7) break;
    }
    bar.distribution=UIStackViewDistributionFillEqually;
    [bar addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:bar action:@selector(drag:)]];
    [host addSubview:bar];[bar place];
}
