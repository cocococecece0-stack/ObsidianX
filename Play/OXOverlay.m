// SPDX-License-Identifier: GPL-3.0-only
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <stdatomic.h>
#import <sys/resource.h>
#import <mach/mach_time.h>
#import "OXDiagnostic.h"
extern double OXReadWaitMS(unsigned *calls);

static atomic_uint swaps, slowFrames, stalls, worst;
static atomic_bool resetWindow;
static double OXCPU(void) {
    struct rusage u = {0};
    getrusage(RUSAGE_SELF,&u);
    return u.ru_utime.tv_sec + u.ru_stime.tv_sec + (u.ru_utime.tv_usec+u.ru_stime.tv_usec)*1e-6;
}
static atomic_int oxHz, oxLimit;
static int OXCap(NSInteger heat) {
    return OXFrameLimit((int)OXInt(@"ox.power",0),(int)heat,(int)OXInt(@"ox.thermalFPS",0));
}
void OXDidSwap(void) {
    static _Thread_local OXPacer pacer;
    int hz=atomic_load_explicit(&oxHz,memory_order_relaxed);
    int cap=atomic_load_explicit(&oxLimit,memory_order_relaxed);
    static _Thread_local double prior;
    if (cap) {
        double remain=prior+1.0/cap-CACurrentMediaTime();
        if (remain>0 && remain<=1.0/cap) {
            static _Thread_local mach_timebase_info_data_t units;
            if (!units.denom) mach_timebase_info(&units);
            mach_wait_until(mach_absolute_time()+(uint64_t)(remain*1e9*units.denom/units.numer));
        }
        prior=CACurrentMediaTime();
        pacer=(OXPacer){0};
    } else if (hz && OXExcessDelay(&pacer,CACurrentMediaTime(),hz)>0) {
        static _Thread_local mach_timebase_info_data_t base;
        if (!base.denom) mach_timebase_info(&base);
        double target=pacer.previous+1.0/hz;
        double delay=target-CACurrentMediaTime();
        if (delay>0) mach_wait_until(mach_absolute_time()+(uint64_t)(delay*1e9*base.denom/base.numer));
        pacer.previous=CACurrentMediaTime();
    }
    static _Thread_local double last;
    double now=CACurrentMediaTime();
    if (last && !atomic_exchange(&resetWindow,false)) {
        unsigned ms = (unsigned)MIN(60000.,(now-last)*1000.+.5);
        if (ms>33) atomic_fetch_add(&slowFrames,1);
        if (ms>=100) atomic_fetch_add(&stalls,1);
        unsigned old=atomic_load(&worst);
        while (ms>old && !atomic_compare_exchange_weak(&worst,&old,ms)) {}
    }
    last=now;
    atomic_fetch_add_explicit(&swaps,1,memory_order_relaxed);
}

@interface OXMeter : UIView
@property(nonatomic,strong) UILabel *badge, *note;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic) NSInteger heat;
@property(nonatomic) double lastSample, lastCPU, began;
@property(nonatomic,strong) NSFileHandle *trace;
@property(nonatomic) BOOL warned;
@end

@implementation OXMeter
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *v = [super hitTest:point withEvent:event];
    return v == self ? nil : v;
}
- (CGPoint)bounded:(CGPoint)p {
    CGRect area = UIEdgeInsetsInsetRect(self.bounds, self.safeAreaInsets);
    CGFloat x = self.badge.bounds.size.width/2 + 6, y = self.badge.bounds.size.height/2 + 2;
    return CGPointMake(MAX(CGRectGetMinX(area)+x, MIN(CGRectGetMaxX(area)-x,p.x)),
                       MAX(CGRectGetMinY(area)+y, MIN(CGRectGetMaxY(area)-y,p.y)));
}
- (void)gamePosition:(NSNotification *)event {
    if (!self.note || OXInt(@"ox.streamer",0)) return;
    NSString *line=[event.object componentsSeparatedByString:@" run tp @s "].lastObject;
    NSArray *parts=[line componentsSeparatedByString:@" "];
    if (parts.count<3) return;
    NSMutableArray *result=[NSMutableArray array];
    for (NSUInteger i=0;i<3;i++) {
        NSScanner *scanner=[NSScanner scannerWithString:parts[i]];
        double number;
        if (![scanner scanDouble:&number] || !scanner.isAtEnd || !isfinite(number) || fabs(number)>32000000) return;
        [result addObject:[NSString stringWithFormat:@"%.0f",floor(number)]];
    }
    if (parts.count >= 4) {
        NSScanner *angle=[NSScanner scannerWithString:parts[3]];
        double yaw;
        if ([angle scanDouble:&yaw] && angle.isAtEnd && isfinite(yaw)) {
            NSInteger sector=((NSInteger)floor((fmod(yaw,360.0)+405.0)/90.0))%4;
            [result addObject:@[@"S",@"W",@"N",@"E"][sector]];
        }
    }
    self.note.adjustsFontSizeToFitWidth=YES;
    self.note.text=[result componentsJoinedByString:@"  "];
}
- (void)copyQuick:(UITapGestureRecognizer *)tap {
    if (OXInt(@"ox.streamer",0)) return;
    NSString *command=[NSUserDefaults.standardUserDefaults stringForKey:@"ox.command"] ?: @"/help";
    if (OXInt(@"ox.sendCommand",0)) {
        [NSNotificationCenter.defaultCenter postNotificationName:@"OXQuickCommand" object:command];
        return;
    }
    UIPasteboard.generalPasteboard.string=command;
    NSString *previous=self.note.text;
    self.note.text=OXText(@"Copied");
    __weak typeof(self) owner=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
        if ([owner.note.text isEqual:OXText(@"Copied")]) owner.note.text=previous;
    });
}
- (void)moveNote:(UIPanGestureRecognizer *)pan {
    CGPoint delta=[pan translationInView:self];
    CGRect area=UIEdgeInsetsInsetRect(self.bounds,self.safeAreaInsets);
    self.note.center=CGPointMake(MAX(CGRectGetMinX(area)+76,MIN(CGRectGetMaxX(area)-76,self.note.center.x+delta.x)),
        MAX(CGRectGetMinY(area)+18,MIN(CGRectGetMaxY(area)-18,self.note.center.y+delta.y)));
    [pan setTranslation:CGPointZero inView:self];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    CGFloat x = [d objectForKey:@"ox.hudX"] ? [d doubleForKey:@"ox.hudX"] : 0.5;
    CGFloat y = [d objectForKey:@"ox.hudY"] ? [d doubleForKey:@"ox.hudY"] : 0;
    self.badge.center = [self bounded:CGPointMake(self.bounds.size.width*x, self.bounds.size.height*y)];
}
- (void)drag:(UIPanGestureRecognizer *)pan {
    CGPoint delta = [pan translationInView:self];
    self.badge.center = [self bounded:CGPointMake(self.badge.center.x+delta.x,self.badge.center.y+delta.y)];
    [pan setTranslation:CGPointZero inView:self];
    if (pan.state == UIGestureRecognizerStateEnded) {
        [NSUserDefaults.standardUserDefaults setDouble:self.badge.center.x/MAX(1,self.bounds.size.width) forKey:@"ox.hudX"];
        [NSUserDefaults.standardUserDefaults setDouble:self.badge.center.y/MAX(1,self.bounds.size.height) forKey:@"ox.hudY"];
    }
}
- (void)poll {
    NSProcessInfo *info = NSProcessInfo.processInfo;
    NSInteger t = info.thermalState;
    atomic_store(&oxLimit, OXCap(t));
    double now = CACurrentMediaTime();
    double cpu = OXCPU();
    double elapsed = now-self.lastSample;
    double work = self.lastSample && elapsed > 0 ? MAX(0,100*(cpu-self.lastCPU)/elapsed) : 0;
    self.lastCPU = cpu;
    unsigned int count = atomic_exchange(&swaps,0);
    unsigned slow=atomic_exchange(&slowFrames,0), hangs=atomic_exchange(&stalls,0), maximum=atomic_exchange(&worst,0);
    unsigned waits = 0;
    double waitMS = OXReadWaitMS(&waits);
    if (self.lastSample && elapsed > 0) {
        NSString *line = [NSString stringWithFormat:@"%.1f,%.1f,%.1f,%ld,%d,%u,%.2f,%d%@,%u,%u,%u\n",
                          now-self.began,count/elapsed,work,(long)t,info.lowPowerModeEnabled,waits,waitMS,self.warned,
                          (!OXInt(@"ox.noStats",1) ? OXThreadSample() : @",-1,-1,-1,-1,-1,-1"),slow,hangs,maximum];
        OXSample(line, t != self.heat || self.warned);
        self.heat = t;
        [self.trace writeData:[line dataUsingEncoding:NSUTF8StringEncoding] error:nil];
    }
    self.lastSample = now;
    self.badge.hidden = !OXInt(@"ox.hud",1) && t < 2 && !self.warned;
    if (!self.badge.hidden) {
        BOOL expanded = OXInt(@"ox.fullHUD",0);
        BOOL showCPU = OXInt(@"ox.cpu",0), showPeak=OXInt(@"ox.jank",0);
        NSString *rate = count && elapsed > .25 ? [NSString stringWithFormat:@"%.0f",count/elapsed] : @"–";
        NSString *text = [NSString stringWithFormat:@"● %@ FPS",rate];
        if (expanded || t >= 2) text=[text stringByAppendingFormat:@" · %@",OXHeat(t)];
        if (showCPU) text=[text stringByAppendingFormat:@" · CPU %.0f%%",work];
        if (showPeak) text=[text stringByAppendingFormat:OXText(@" · %u ms"),maximum];
        if (self.warned) text=OXText(@"Low memory");
        if (t==3) text=OXText(@"Critical heat");
        NSInteger level=self.warned?3:MIN(3,MAX(0,t));
        if (![self.badge.text isEqualToString:text] || self.badge.tag!=level+1) {
            self.badge.tag=level+1;
            self.badge.text=text;
            self.badge.accessibilityLabel=[NSString stringWithFormat:@"%@, %@",text,OXHeat(t)];
            UIColor *signal=(@[[UIColor colorWithRed:.42 green:1 blue:.81 alpha:1],UIColor.systemYellowColor,UIColor.systemOrangeColor,UIColor.systemRedColor])[level];
            self.badge.layer.borderColor=signal.CGColor;
            self.badge.textColor=level>=2?UIColor.whiteColor:signal;
            CGFloat width=MAX(54,ceil([text sizeWithAttributes:@{NSFontAttributeName:self.badge.font}].width)+12);
            CGFloat height=expanded?24:17;
            self.badge.bounds=CGRectMake(0,0,MIN(width,MAX(68,self.bounds.size.width-100)),height);
            self.badge.center=[self bounded:self.badge.center];
        }
    }
    self.warned = NO;
}
- (void)resume:(NSNotification *)note {
    atomic_store(&resetWindow,true); self.lastSample=0; [self poll];
}
- (void)memory:(NSNotification *)note { self.warned = YES; [self poll]; }
- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self.timer invalidate];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self.trace closeFile]; self.trace = nil;
    atomic_store(&oxLimit,self.window ? OXCap(NSProcessInfo.processInfo.thermalState) : 0);
    atomic_store(&oxHz, self.window && !OXInt(@"ox.unpaced",0) ? (int)self.window.screen.maximumFramesPerSecond : 0);
    if (!self.window) return;
    if (self.note) [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(gamePosition:) name:@"OXGamePosition" object:nil];
    self.lastSample = 0; self.began = CACurrentMediaTime();
    if (OXInt(@"ox.trace",0)) {
        NSString *folder = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES).firstObject;
        NSString *path = [folder stringByAppendingPathComponent:[NSString stringWithFormat:@"ObsidianX-%.0f.csv",NSDate.date.timeIntervalSince1970]];
        if ([OXSampleHeader() writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]) {
            self.trace = [NSFileHandle fileHandleForWritingAtPath:path];
            [self.trace seekToEndOfFile];
        }
    }
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(memory:) name:UIApplicationDidReceiveMemoryWarningNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(resume:) name:UIApplicationDidBecomeActiveNotification object:nil];
    [self resume:nil];
    __weak OXMeter *weak = self;
    self.timer = [NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer){ [weak poll]; }];
    self.timer.tolerance=.08;
    [[NSRunLoop mainRunLoop] addTimer:self.timer forMode:NSRunLoopCommonModes];
}
- (void)dealloc { [_timer invalidate]; }
@end

void OXAttachMeter(UIView *host) {
    OXMeter *meter = [[OXMeter alloc] initWithFrame:host.bounds];
    meter.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    UILabel *badge = [[UILabel alloc] initWithFrame:CGRectMake(0,0,54,17)];
    badge.backgroundColor = [UIColor colorWithRed:.055 green:.035 blue:.1 alpha:OXInt(@"ox.opacity",75)/100.0];
    badge.layer.cornerRadius = 6;
    badge.layer.borderColor = [UIColor colorWithRed:.73 green:.4 blue:1 alpha:.45].CGColor;
    badge.layer.borderWidth = 1;
    badge.clipsToBounds = YES;
    badge.font = [UIFont monospacedDigitSystemFontOfSize:(OXInt(@"ox.fullHUD",0)?12:10) weight:UIFontWeightSemibold];
    badge.adjustsFontSizeToFitWidth = YES;
    badge.textAlignment = NSTextAlignmentCenter;
    badge.userInteractionEnabled = OXInt(@"ox.moveHUD",0) != 0;
    if (badge.userInteractionEnabled) badge.accessibilityHint = OXText(@"Drag to reposition");
    [badge addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:meter action:@selector(drag:)]];
    meter.badge = badge;
    [meter addSubview:badge];
    if (OXInt(@"ox.floating",0) && !OXInt(@"ox.streamer",0)) {
        UILabel *note=[[UILabel alloc] initWithFrame:CGRectMake(78,45,150,32)];
        note.backgroundColor=badge.backgroundColor;
        note.textColor=UIColor.whiteColor;
        note.layer.cornerRadius=9; note.clipsToBounds=YES;
        note.font=[UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
        note.textAlignment=NSTextAlignmentCenter;
        NSString *text=[NSUserDefaults.standardUserDefaults stringForKey:@"ox.note"];
        note.text=text.length ? text : OXText(@"Command");
        note.userInteractionEnabled=YES;
        [note addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:meter action:@selector(copyQuick:)]];
        [note addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:meter action:@selector(moveNote:)]];
        meter.note=note;
        [meter addSubview:note];
    }
    [host addSubview:meter];
}
