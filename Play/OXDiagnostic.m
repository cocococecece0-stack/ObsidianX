// SPDX-License-Identifier: GPL-3.0-only
#import <UIKit/UIKit.h>
#import <mach/mach.h>
#import "OXDiagnostic.h"

static dispatch_queue_t OXReports(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("dev.obsidianx.diagnostics", DISPATCH_QUEUE_SERIAL); });
    return q;
}
static NSString *OXCache(void) {
    return [NSSearchPathForDirectoriesInDomains(NSCachesDirectory,NSUserDomainMask,YES).firstObject
            stringByAppendingPathComponent:@"ox-session.plist"];
}
static NSString *OXHome(void) {
    return getenv("AME_HOME") ? [@(getenv("AME_HOME")) stringByResolvingSymlinksInPath] : nil;
}

// Mutated only on OXReports. Keep at most the last two minutes on disk, even
// when the user has not opted into recording a full Documents CSV.
static NSMutableDictionary *session;
static NSMutableArray *samples;
static unsigned pending;
static NSMutableDictionary *metric;
static NSTimeInterval lastSave;
static void OXCommitStats(void) {
    if (!metric) return;
    NSUserDefaults *d=NSUserDefaults.standardUserDefaults;
    NSMutableArray *history=[[d arrayForKey:@"ox.sessions"] mutableCopy] ?: [NSMutableArray new];
    if ([history.firstObject[@"start"] isEqual:metric[@"start"]]) [history removeObjectAtIndex:0];
    [history insertObject:[metric copy] atIndex:0];
    if (history.count>256) [history removeLastObject];
    [d setObject:history forKey:@"ox.sessions"];
    NSString *key=[@"ox.time." stringByAppendingString:metric[@"key"]];
    [d setDouble:[metric[@"prior"] doubleValue]+[metric[@"duration"] doubleValue] forKey:key];
    lastSave=NSDate.date.timeIntervalSince1970;
}
static void OXPersist(void) {
    if (!session) return;
    session[@"recent"] = samples;
    [session writeToFile:OXCache() atomically:YES];
    pending = 0;
}
void OXRecordLaunch(NSString *game, NSString *version, NSString *javaHome, int heap, int width, int height) {
    NSString *home = [OXHome() stringByAppendingString:@"/instances/"];
    NSString *path = game.stringByResolvingSymlinksInPath;
    NSString *relative = home && [path hasPrefix:home] ? [path substringFromIndex:home.length] : @"";
    NSString *renderer = getenv("RENDERER") ? @(getenv("RENDERER")) : @"auto";
    NSString *label = @"other";
    for (NSString *known in @[@"gl4es",@"mobileglues",@"angle",@"zink",@"virgl",@"auto"]) {
        if ([renderer.lowercaseString containsString:known]) { label = known; break; }
    }
    NSString *runtime = javaHome.lastPathComponent;
    NSArray *parts = [runtime componentsSeparatedByString:@"-"];
    NSMutableDictionary *record = [@{
        @"start":NSDate.date, @"relative":relative, @"version":OXVersionLabel(version),
        @"java":@(parts.count >= 2 ? [parts[1] integerValue] : 0),
        @"renderer":label, @"heap":@(heap), @"width":@(width), @"height":@(height),
        @"wait":@(!OXInt(@"ox.legacyWait",0)), @"cpu_budget":@(OXBudget()),
        @"chunk_workers":@(OXChunkBudget(OXBudget())),@"light":@(OXInt(@"ox.light",0))
    } mutableCopy];
    dispatch_sync(OXReports(), ^{
        session = record;
        NSString *key=path.lastPathComponent;
        NSString *mods=[path stringByAppendingPathComponent:@"mods"];
        NSArray *files=[NSFileManager.defaultManager contentsOfDirectoryAtPath:mods error:nil];
        NSUInteger count=0;
        for (NSString *file in files) if ([file.pathExtension.lowercaseString isEqual:@"jar"]) count++;
        metric=[@{@"key":key,@"start":record[@"start"],@"duration":@0,@"mods":@(count),
            @"prior":@([NSUserDefaults.standardUserDefaults doubleForKey:[@"ox.time." stringByAppendingString:key]])} mutableCopy];
        OXCommitStats();
        samples = [NSMutableArray array];
        OXPersist();
    });
}
void OXSample(NSString *line, BOOL urgent) {
    dispatch_async(OXReports(), ^{
        if (!session) return;
        OXAppendSample(samples,line);
        NSDate *start=metric[@"start"];
        NSArray *cols=[line componentsSeparatedByString:@","];
        if (cols.count>=2 && start) {
            double fps=[cols[1] doubleValue];
            metric[@"duration"]=@(-start.timeIntervalSinceNow);
            if (fps>0) {
                if (!metric[@"first"]) metric[@"first"]=metric[@"duration"];
                NSInteger n=[metric[@"n"] integerValue]+1;
                double avg=[metric[@"fps"] doubleValue];
                metric[@"fps"]=@(avg+(fps-avg)/n);
                metric[@"n"]=@(n);
            }
            if (NSDate.date.timeIntervalSince1970-lastSave>=15 || urgent || !metric[@"ram"]) {
                mach_task_basic_info_data_t info;
                mach_msg_type_number_t len=MACH_TASK_BASIC_INFO_COUNT;
                if (task_info(mach_task_self(),MACH_TASK_BASIC_INFO,(task_info_t)&info,&len)==KERN_SUCCESS)
                    metric[@"ram"]=@(MAX([metric[@"ram"] doubleValue],info.resident_size/1048576.0));
                OXCommitStats();
            }
        }
        if (++pending >= 5 || urgent || samples.count == 1) OXPersist();
    });
}
void OXRecordExit(int code) {
    dispatch_sync(OXReports(), ^{
        session[@"exit"] = @(code);
        metric[@"exit"]=@(code);
        if (metric[@"start"]) metric[@"duration"]=@(-[metric[@"start"] timeIntervalSinceNow]);
        OXCommitStats();
        metric=nil;
        OXPersist();
    });
}
static NSString *OXReport(void) {
    struct utsname u = {0};
    uname(&u);
    NSDictionary *s = session ?: [NSDictionary dictionaryWithContentsOfFile:OXCache()];
    NSProcessInfo *info = NSProcessInfo.processInfo;
    NSOperatingSystemVersion os = info.operatingSystemVersion;
    NSMutableString *out = [NSMutableString stringWithFormat:
        @"%@ / diagnostics 4\n%s / iOS %ld.%ld.%ld / RAM %llu MiB\n",
        OXBuildLabel(),u.machine,(long)os.majorVersion,(long)os.minorVersion,(long)os.patchVersion,info.physicalMemory>>20];
    NSString *home = OXHome();
    if (s) {
        [out appendFormat:@"Minecraft %@ / Java %@ / renderer %@\n",s[@"version"],s[@"java"],s[@"renderer"]];
        for (NSString *key in @[@"width",@"height",@"heap",@"wait",@"cpu_budget",@"chunk_workers",@"light",@"exit"]) {
            if (s[key]) [out appendFormat:@"%@=%ld ",key,(long)[s[key] integerValue]];
        }
        [out appendString:@"\n"];
        NSString *relative = s[@"relative"];
        if (home && [relative isKindOfClass:NSString.class] && relative.length) {
            NSString *instances = [home stringByAppendingPathComponent:@"instances"];
            NSString *game = [instances stringByAppendingPathComponent:relative].stringByResolvingSymlinksInPath;
            if ([game hasPrefix:[instances stringByAppendingString:@"/"]] && [s[@"start"] isKindOfClass:NSDate.class]) {
                NSDate *start = [s[@"start"] dateByAddingTimeInterval:-1];
                NSString *latest = [game stringByAppendingPathComponent:@"logs/latest.log"];
                NSDate *date = [NSFileManager.defaultManager attributesOfItemAtPath:latest error:nil].fileModificationDate;
                if (date && [date compare:start] != NSOrderedAscending)
                    [out appendFormat:@"\n[game]\n%@\n",OXSignals(OXLogPart(game,latest,NO))];
                NSString *crash = OXRecentCrash(game,start);
                if (crash) [out appendFormat:@"\n[crash]\n%@\n",OXSignals(OXLogPart(game,crash,YES))];
            }
        }
    } else [out appendString:OXText(@"No game samples saved.\n")];
    for (NSString *name in @[@"latestlog.old.txt",@"latestlog.txt"]) {
        NSString *text = OXLogPart(home,[home stringByAppendingPathComponent:name],NO);
        if (text) [out appendFormat:@"\n[%@]\n%@\n",name,OXSignals(text)];
    }
    [out appendString:@"\n[measurements]\n"];
    [out appendString:OXSampleHeader()];
    for (NSString *line in s[@"recent"]) {
        if (![line isKindOfClass:NSString.class] || line.length>1024) continue;
        if ([line rangeOfString:@"^[0-9.,+-]+\\n?$" options:NSRegularExpressionSearch].location==NSNotFound) continue;
        [out appendString:line];
    }
    if (OXInt(@"ox.streamer",0)) {
        // Keep the numeric CSV samples intact. They contain only typed metrics.
        NSUInteger offset = [out rangeOfString:@"\n"].location;
        NSUInteger tail = out.length - [out rangeOfString:@"\n[measurements]\n"].location;
        NSString *dir = [home stringByAppendingPathComponent:@"accounts"];
        for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:nil]) {
            if (![name.pathExtension.lowercaseString isEqual:@"json"]) continue;
            NSString *nick = name.stringByDeletingPathExtension;
            if (nick.length >= 3) {
                [out replaceOccurrencesOfString:nick withString:@"***" options:NSCaseInsensitiveSearch range:NSMakeRange(offset,out.length-tail-offset)];
            }
        }
        NSString *mask = @"(?i)(?:/(?:private/)?var/mobile/[^\\r\\n]*|(?:\\d{1,3}\\.){3}\\d{1,3}|(?:[a-f0-9]{0,4}:){2,7}[a-f0-9]{0,4}|(?:[\\p{L}0-9_-]+\\.)+[\\p{L}]{2,})";
        [out replaceOccurrencesOfString:mask withString:@"***" options:NSRegularExpressionSearch range:NSMakeRange(offset,out.length-tail-offset)];
    }
    return out;
}

@interface OXPreview : UIViewController
@property(nonatomic,copy) NSString *report;
@end
@implementation OXPreview
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = OXText(@"Diagnostics");
    UITextView *text = [UITextView new];
    text.editable = NO;
    text.backgroundColor = UIColor.systemBackgroundColor;
    text.textColor = UIColor.labelColor;
    text.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
    text.textContainerInset = UIEdgeInsetsMake(16,16,16,16);
    text.text = self.report;
    self.view = text;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:OXText(@"Share") style:UIBarButtonItemStyleDone target:self action:@selector(share)];
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)share {
    NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"ObsidianX-%@.txt",[NSUUID.UUID.UUIDString substringToIndex:8]]]];
    NSError *error = nil;
    BOOL ok = [self.report writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:&error];
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:ok ? @[url] : @[self.report] applicationActivities:nil];
    sheet.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItem;
    sheet.completionWithItemsHandler = ^(UIActivityType type, BOOL done, NSArray *results, NSError *err) {
        if (ok) [NSFileManager.defaultManager removeItemAtURL:url error:nil];
    };
    [self presentViewController:sheet animated:YES completion:nil];
}
@end

void OXShareDiagnostics(UIViewController *vc, UIView *anchor) {
    if (!vc.view.window || vc.presentedViewController) return;
    dispatch_async(OXReports(), ^{
        NSString *text = OXReport();
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!vc.view.window || vc.presentedViewController) return;
            OXPreview *preview = [OXPreview new];
            preview.report = text;
            UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:preview];
            nav.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
            nav.modalPresentationStyle = UIModalPresentationFormSheet;
            [vc presentViewController:nav animated:YES completion:nil];
        });
    });
}
