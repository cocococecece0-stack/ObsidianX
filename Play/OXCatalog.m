// SPDX-License-Identifier: GPL-3.0-only
#import "OXCatalog.h"
#import "OXTheme.h"
#import "PLProfiles.h"
#import "LauncherNavigationController.h"

#import <CommonCrypto/CommonDigest.h>

@interface OXBackup : NSObject
+ (NSString *)snapshot:(NSString *)folder;
@end

@interface LauncherNavigationController (Versions)
- (void)reloadProfileList;
@end

static NSString *OXGame(void) { return @(getenv("GAME_DIR")); }
static BOOL OXSafe(id s) {
    if (![s isKindOfClass:NSString.class] || ![s length] || [s length]>180) return NO;
    return ![s hasPrefix:@"."] && ![s containsString:@"/"] && ![s containsString:@"\\"] && ![s containsString:@".."];
}
static void OXAlert(UIViewController *vc, NSString *s) {
    if (!vc.view.window || vc.presentedViewController) return;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"ObsidianX" message:s preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [vc presentViewController:a animated:YES completion:nil];
}
static void OXChooseItem(UIViewController *vc, NSString *title, NSArray *labels, void (^pick)(NSUInteger)) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [labels enumerateObjectsUsingBlock:^(NSString *label,NSUInteger i, BOOL *stop){
        [a addAction:[UIAlertAction actionWithTitle:label style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
            dispatch_async(dispatch_get_main_queue(), ^{ pick(i); });
        }]];
    }];
    [a addAction:[UIAlertAction actionWithTitle:OXText(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = vc.view;
    a.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(vc.view.bounds),CGRectGetMidY(vc.view.bounds),1,1);
    [vc presentViewController:a animated:YES completion:nil];
}
static NSURLSessionDataTask *OXGet(NSURL *url, NSString *hash, void (^callback)(id,NSString *)) {
    if (OXInt(@"ox.cacheOnly",0) || ![url.scheme isEqual:@"https"] || ![@[@"meta.fabricmc.net",@"api.modrinth.com",@"cdn.modrinth.com"] containsObject:url.host]) {
        callback(nil,OXText(@"Disable cache-only mode and check the source.")); return nil;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.allowsCellularAccess = !OXInt(@"ox.wifi",0);
    [request setValue:@"cocococecece0-stack/ObsidianX/1.0 (https://github.com/cocococecece0-stack/ObsidianX)" forHTTPHeaderField:@"User-Agent"];
    NSURLSessionDataTask *task = [NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSString *message = error.localizedDescription;
        id result = nil;
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        if (!error && (status!=200 || ![response.URL.host isEqual:url.host])) message = [NSString stringWithFormat:OXText(@"Server response %ld"),(long)status];
        if (hash && data.length>67108864) message=OXText(@"JAR size mismatch.");
        if (!message && hash) {
            unsigned char digest[CC_SHA512_DIGEST_LENGTH];
            CC_SHA512(data.bytes,(CC_LONG)data.length,digest);
            NSMutableString *hex = [NSMutableString string];
            for (int i=0;i<CC_SHA512_DIGEST_LENGTH;i++) [hex appendFormat:@"%02x",digest[i]];
            if ([hex isEqual:hash]) result = data; else message = OXText(@"Mod checksum mismatch.");
        } else if (!message) {
            result = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:nil];
            if (!result) message = OXText(@"Invalid server response.");
        }
        dispatch_async(dispatch_get_main_queue(), ^{ callback(result,message); });
    }];
    [task resume]; return task;
}

@interface OXCatalog () <UISearchBarDelegate>
@property(nonatomic,strong) NSArray *entries;
@property(nonatomic,strong) UISearchBar *query;
@property(nonatomic,strong) UISegmentedControl *filter;
@property(nonatomic,strong) NSURLSessionDataTask *task;
@end

@implementation OXCatalog
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = OXText(@"Library");
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(manifest:) name:@"OXManifestChanged" object:nil];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:OXText(@"Instances") style:UIBarButtonItemStylePlain target:self action:@selector(profiles)];
    self.filter = [[UISegmentedControl alloc] initWithItems:@[OXText(@"Releases"),OXText(@"Snapshots"),OXText(@"Archive"),OXText(@"On device")]];
    self.filter.selectedSegmentIndex = OXInt(@"ox.cacheOnly",0) ? 3 : 0;
    [self.filter addTarget:self action:@selector(refresh) forControlEvents:UIControlEventValueChanged];
    self.query = [UISearchBar new]; self.query.delegate = self;
    self.query.searchBarStyle = UISearchBarStyleMinimal;
    self.query.placeholder = OXText(@"Find version");
    self.filter.selectedSegmentTintColor=OXRGB(0x743353);
    self.filter.backgroundColor=OXPanel();
    self.tableView.separatorStyle=UITableViewCellSeparatorStyleNone;
    self.tableView.rowHeight=58;
    UIStackView *head = [[UIStackView alloc] initWithArrangedSubviews:@[self.query,self.filter]];
    head.axis = UILayoutConstraintAxisVertical;
    head.frame = CGRectMake(0,0,320,88);
    UIView *header=[[UIView alloc] initWithFrame:CGRectMake(0,0,320,102)];
    [header addSubview:head]; head.translatesAutoresizingMaskIntoConstraints=NO;
    [NSLayoutConstraint activateConstraints:@[
        [head.leadingAnchor constraintEqualToAnchor:header.safeAreaLayoutGuide.leadingAnchor constant:14],
        [head.trailingAnchor constraintEqualToAnchor:header.safeAreaLayoutGuide.trailingAnchor constant:-14],
        [head.topAnchor constraintEqualToAnchor:header.topAnchor],
        [head.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:-12]
    ]];
    self.tableView.tableHeaderView = header;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated]; OXStyle(self);
    [self.navigationController setToolbarHidden:YES animated:NO];
    [self refresh];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated]; [self.task cancel]; self.task = nil;
}
- (void)profiles { OXPush(self,[OXInstances new]); }
- (void)manifest:(NSNotification *)n { if (self.isViewLoaded) [self refresh]; }
- (void)retry {
    OXSet(@"ox.cacheOnly",0);
    self.query.text=@"";
    self.filter.selectedSegmentIndex=0;
    [NSNotificationCenter.defaultCenter postNotificationName:@"OXNetworkChanged" object:nil];
    [self refresh];
}
- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)text { [self refresh]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar { [searchBar resignFirstResponder]; }
- (void)refresh {
    NSInteger tab = self.filter.selectedSegmentIndex;
    NSMutableArray *list = [NSMutableArray array];
    NSArray *source = remoteVersionList.copy;
    if (tab==3) {
        NSMutableArray *local = [NSMutableArray array];
        NSString *versions = [OXGame() stringByAppendingPathComponent:@"versions"];
        for (NSString *v in [NSFileManager.defaultManager contentsOfDirectoryAtPath:versions error:nil]) {
            NSString *json = [[versions stringByAppendingPathComponent:v] stringByAppendingPathComponent:[v stringByAppendingPathExtension:@"json"]];
            if (OXSafe(v) && [NSFileManager.defaultManager fileExistsAtPath:json]) [local addObject:@{@"id":v,@"type":@"local"}];
        }
        source = local;
    }
    for (NSDictionary *v in source) {
        NSString *identifier = v[@"id"], *type = v[@"type"];
        if (!OXSafe(identifier) || [identifier hasPrefix:@"latest-"]) continue;
        if (tab==0 && ![type isEqual:@"release"]) continue;
        if (tab==1 && ![type isEqual:@"snapshot"]) continue;
        if (tab==2 && ![type hasPrefix:@"old_"]) continue;
        if (self.query.text.length && ![identifier localizedCaseInsensitiveContainsString:self.query.text]) continue;
        [list addObject:v];
    }
    self.entries = list;
    self.navigationItem.prompt = nil;
    self.tableView.backgroundView=nil;
    self.tableView.tableFooterView=nil;
    if (!list.count) {
        BOOL offline=OXInt(@"ox.cacheOnly",0);
        UIView *empty=[[UIView alloc] initWithFrame:CGRectMake(0,0,self.tableView.bounds.size.width,110)];
        UILabel *message=[[UILabel alloc] initWithFrame:CGRectMake(35,2,MAX(1,empty.bounds.size.width-70),48)];
        message.autoresizingMask=UIViewAutoresizingFlexibleWidth; message.numberOfLines=0;
        message.textAlignment=NSTextAlignmentCenter;
        message.font=[UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
        message.textColor=UIColor.secondaryLabelColor;
        message.text=self.query.text.length ? OXText(@"No matches. Change your search.") :
            offline ? OXText(@"Cache-only mode disables the online catalog.") :
            tab==3?OXText(@"No versions on device yet."):OXText(@"Empty list. Check network and filters.");
        [empty addSubview:message];
        UIButton *retry=[UIButton buttonWithType:UIButtonTypeSystem];
        retry.frame=CGRectMake((empty.bounds.size.width-268)/2,54,268,44);
        retry.autoresizingMask=UIViewAutoresizingFlexibleLeftMargin|UIViewAutoresizingFlexibleRightMargin;
        [retry setTitle:offline?OXText(@"Enable network and download"):OXText(@"Refresh catalog") forState:0];
        [retry setTitleColor:UIColor.whiteColor forState:0];
        [retry addTarget:self action:@selector(retry) forControlEvents:UIControlEventTouchUpInside];
        OXPaint(retry,OXPrimary); [empty addSubview:retry]; self.tableView.tableFooterView=empty;
    }
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return self.entries.count; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [table dequeueReusableCellWithIdentifier:@"release"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"release"];
    NSDictionary *v = self.entries[ip.row];
    c.backgroundColor = UIColor.clearColor;
    if (![c.backgroundView isKindOfClass:OXPlate.class]) {
        OXPlate *plate=[OXPlate new]; plate.style=OXList; c.backgroundView=plate;
    }
    c.imageView.image=[UIImage systemImageNamed:@"shippingbox"];
    c.tintColor=OXAccent(); c.textLabel.text = v[@"id"];
    c.detailTextLabel.text = [v[@"type"] isEqual:@"local"] ? OXText(@"Metadata available") : [v[@"type"] isEqual:@"release"] ? [NSString stringWithFormat:@"Java %ld+",(long)OXJavaForVersion(v[@"id"])] : OXText(@"Experimental");
    c.detailTextLabel.textColor = OXAccent();
    c.accessoryType = [v[@"id"] isEqual:PLProfiles.current.selectedProfile[@"lastVersionId"]] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryDisclosureIndicator;
    return c;
}
- (void)selectID:(NSString *)identifier {
    PLProfiles *p = PLProfiles.current;
    NSMutableDictionary *profiles = [p.profiles mutableCopy] ?: [NSMutableDictionary new];
    NSString *name = [@"OX " stringByAppendingString:identifier];
    if (profiles[name] && ![profiles[name][@"lastVersionId"] isEqual:identifier]) {
        OXAlert(self,OXText(@"Profile already exists.")); return;
    }
    if (!profiles[name]) {
        NSString *folder = [@"ox-" stringByAppendingString:identifier];
        if (![NSFileManager.defaultManager createDirectoryAtPath:[OXGame() stringByAppendingPathComponent:folder] withIntermediateDirectories:YES attributes:nil error:nil]) {
            OXAlert(self,OXText(@"Cannot create instance folder.")); return;
        }
        profiles[name] = [@{@"name":name,@"lastVersionId":identifier,@"gameDir":folder} mutableCopy];
    }
    p.profileDict[@"profiles"] = profiles;
    p.selectedProfileName = name;
    [p save];
    [(LauncherNavigationController *)self.navigationController reloadProfileList];
    [self.navigationController popToRootViewControllerAnimated:YES];
}
- (void)fabric:(NSString *)version {
    if (![[NSPredicate predicateWithFormat:@"SELF MATCHES %@",@"[0-9.]+"] evaluateWithObject:version]) return;
    self.title = OXText(@"Downloading Fabric…");
    NSURL *index = [NSURL URLWithString:[@"https://meta.fabricmc.net/v2/versions/loader/" stringByAppendingString:version]];
    self.task = OXGet(index,nil,^(NSArray *list, NSString *error){
        self.title = OXText(@"Library");
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(manifest:) name:@"OXManifestChanged" object:nil];
        if (!self.view.window) return;
        NSString *loader = nil;
        if ([list isKindOfClass:NSArray.class]) for (NSDictionary *v in list) {
            if ([v[@"loader"][@"stable"] boolValue]) { loader = v[@"loader"][@"version"]; break; }
        }
        if (!OXSafe(loader)) { OXAlert(self,error ?: OXText(@"No stable loader for this version.")); return; }
        NSString *path = [NSString stringWithFormat:@"%@/%@/profile/json",index.absoluteString,loader];
        self.task = OXGet([NSURL URLWithString:path], nil, ^(NSDictionary *json,NSString *failure){
            if (!self.view.window) return;
            if (![json isKindOfClass:NSDictionary.class] || ![json[@"inheritsFrom"] isEqual:version] ||
                !OXSafe(json[@"id"]) || ![json[@"id"] hasPrefix:@"fabric-loader-"] ||
                ![json[@"libraries"] count]) { OXAlert(self,failure ?: OXText(@"Fabric profile validation failed.")); return; }
            NSString *folder = [[OXGame() stringByAppendingPathComponent:@"versions"] stringByAppendingPathComponent:json[@"id"]];
            NSString *file = [folder stringByAppendingPathComponent:[json[@"id"] stringByAppendingPathExtension:@"json"]];
            NSError *err = nil;
            if (![NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:&err] ||
                ![[NSJSONSerialization dataWithJSONObject:json options:0 error:nil] writeToFile:file options:NSDataWritingAtomic error:&err]) {
                OXAlert(self,err.localizedDescription); return;
            }
            [self selectID:json[@"id"]];
        });
    });
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [table deselectRowAtIndexPath:ip animated:YES];
    NSDictionary *v = self.entries[ip.row]; NSString *identifier = v[@"id"];
    if (![v[@"type"] isEqual:@"release"] || OXJavaForVersion(identifier)<17) { [self selectID:identifier]; return; }
    OXChooseItem(self,identifier,@[@"Vanilla",OXText(@"Install Fabric")],^(NSUInteger i){
        if (i==0) [self selectID:identifier]; else [self fabric:identifier];
    });
}
@end


@interface OXMods () <UISearchBarDelegate>
@property(nonatomic,strong) UISearchBar *query;
@property(nonatomic,strong) UISegmentedControl *filter;
@property(nonatomic,strong) NSArray *items;
@property(nonatomic,copy) NSString *folder, *version;
@property(nonatomic,strong) NSURLSessionDataTask *task;
@property(nonatomic,strong) UILabel *empty;
@property(nonatomic) BOOL installing;
@property(nonatomic,strong) NSURL *stage;
@end

@implementation OXMods
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = OXText(@"Mods");
    NSString *identifier = PLProfiles.current.selectedProfile[@"lastVersionId"];
    NSString *game = [PLProfiles resolveKeyForCurrentProfile:@"gameDir"];
    if ([identifier hasPrefix:@"fabric-loader-"] && ([game isEqual:@"."] || OXSafe(game))) {
        // GAME_DIR is the launcher's own symlink. Resolve just that root before checking children.
        NSString *root=OXGame().stringByResolvingSymlinksInPath;
        NSString *path=[[[root stringByAppendingPathComponent:game] stringByAppendingPathComponent:@"mods"] stringByStandardizingPath];
        if ([path.stringByResolvingSymlinksInPath isEqual:path]) {
            self.version = [identifier componentsSeparatedByString:@"-"].lastObject;
            self.folder = path;
        }
    }
    self.query = [UISearchBar new]; self.query.delegate = self;
    self.query.searchBarStyle = UISearchBarStyleMinimal; self.query.placeholder = OXText(@"Modrinth · mod name");
    self.filter = [[UISegmentedControl alloc] initWithItems:@[OXText(@"Fabric catalog"),OXText(@"Installed")]];
    [self.filter addTarget:self action:@selector(refresh) forControlEvents:UIControlEventValueChanged];
    self.filter.selectedSegmentIndex = OXInt(@"ox.cacheOnly",0) ? 1 : 0;
    UIStackView *head = [[UIStackView alloc] initWithArrangedSubviews:@[self.query,self.filter]];
    head.axis = UILayoutConstraintAxisVertical; head.frame = CGRectMake(0,0,360,88); self.tableView.tableHeaderView = head;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.empty = [UILabel new]; self.empty.numberOfLines = 0; self.empty.textAlignment = NSTextAlignmentCenter;
    self.empty.textColor = UIColor.secondaryLabelColor;
    self.tableView.tableFooterView = self.empty;
    [self refresh];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; OXStyle(self); }
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; [self.task cancel]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar { [searchBar resignFirstResponder]; [self refresh]; }
- (void)status:(NSString *)s {
    self.empty.text = s;
    self.empty.frame = CGRectMake(0,0,self.tableView.bounds.size.width,s.length ? 80 : 1);
    self.tableView.tableFooterView = self.empty; [self.tableView reloadData];
}
- (void)refresh {
    if (self.installing) return;
    [self.task cancel]; self.task = nil;
    self.items = @[];
    if (!self.version) {
        [self status:OXText(@"Open Versions and choose Fabric for 1.17 or later.")];
        return;
    }
    self.title = [@"Fabric  /  " stringByAppendingString:self.version];
    if (self.filter.selectedSegmentIndex == 1) {
        NSMutableArray *items = [NSMutableArray array];
        for (NSString *f in [NSFileManager.defaultManager contentsOfDirectoryAtPath:self.folder error:nil]) {
            if (([f hasSuffix:@".jar"] || [f hasSuffix:@".jar.disabled"]) && OXSafe(f) &&
                (!self.query.text.length || [f localizedCaseInsensitiveContainsString:self.query.text])) [items addObject:f];
        }
        self.items = [items sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
        [self status:items.count ? @"" : OXText(@"No installed mods match.")];
        return;
    }
    [self status:OXText(@"Searching Modrinth…")];
    NSArray *facets = @[@[@"project_type:mod"],@[@"categories:fabric"],@[[@"versions:" stringByAppendingString:self.version]]];
    NSString *filters = [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:facets options:0 error:nil] encoding:NSUTF8StringEncoding];
    NSURLComponents *url = [NSURLComponents componentsWithString:@"https://api.modrinth.com/v2/search"];
    url.queryItems = @[[NSURLQueryItem queryItemWithName:@"query" value:self.query.text ?: @""],
        [NSURLQueryItem queryItemWithName:@"facets" value:filters], [NSURLQueryItem queryItemWithName:@"limit" value:@"40"]];
    self.task = OXGet(url.URL,nil,^(NSDictionary *json,NSString *error){
        if (self.installing) return;
        if (error && !json && self.task.state==NSURLSessionTaskStateRunning) return;
        self.items = [json isKindOfClass:NSDictionary.class] ? json[@"hits"] : @[];
        [self status:error ?: (self.items.count ? @"" : OXText(@"No matches"))];
    });
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {return self.items.count;}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.backgroundColor = UIColor.clearColor;
    OXPlate *plate=[OXPlate new]; plate.style=OXList; cell.backgroundView=plate;
    id obj = self.items[ip.row];
    BOOL local = [obj isKindOfClass:NSString.class];
    cell.textLabel.text = local ? obj : obj[@"title"];
    cell.detailTextLabel.text = local ? ([obj hasSuffix:@".disabled"] ? OXText(@"Disabled") : OXText(@"Enabled")) : obj[@"description"];
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}
- (void)finish:(NSString *)message {
    [NSNotificationCenter.defaultCenter postNotificationName:@"OXModStage" object:@(-1)];
    if (self.stage) [NSFileManager.defaultManager removeItemAtURL:self.stage error:nil];
    self.stage=nil;
    self.installing = NO; self.filter.enabled = self.query.userInteractionEnabled = YES;
    self.title = [@"Fabric  /  " stringByAppendingString:self.version];
    if (message) OXAlert(self,message);
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [table deselectRowAtIndexPath:ip animated:YES];
    if (self.installing) return;
    id item = self.items[ip.row];
    if ([item isKindOfClass:NSString.class]) {
        BOOL disabled = [item hasSuffix:@".disabled"];
        OXChooseItem(self,item,@[disabled ? OXText(@"Enable") : OXText(@"Disable")],^(NSUInteger index){
            NSString *from = [self.folder stringByAppendingPathComponent:item];
            NSString *to = disabled ? from.stringByDeletingPathExtension : [from stringByAppendingPathExtension:@"disabled"];
            NSError *err = nil;
            NSString *failure=[OXBackup snapshot:self.folder.stringByDeletingLastPathComponent];
            if (failure) { OXAlert(self,failure); return; }
            if (![NSFileManager.defaultManager moveItemAtPath:from toPath:to error:&err]) OXAlert(self,err.localizedDescription);
            [self refresh];
        });
        return;
    }
    if (!OXSafe(item[@"project_id"])) return;
    [self resolveProjects:@[item[@"project_id"]]];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!self.optimize || !self.version) return;
    if (OXInt(@"ox.cacheOnly",0)) { [self status:OXText(@"Disable cache-only mode and check the source.")]; return; }
    self.optimize=NO;
    NSData *json=[@"[\"sodium\",\"lithium\",\"ferrite-core\"]" dataUsingEncoding:NSUTF8StringEncoding];
    [self resolveProjects:[NSJSONSerialization JSONObjectWithData:json options:0 error:nil]];
}
- (void)resolveProjects:(NSArray *)projects {
    if (self.installing || !self.version) return;
    self.installing=YES;
    [self.task cancel];
    self.filter.enabled=self.query.userInteractionEnabled=NO;
    self.title=OXText(@"Checking version…");
    [NSNotificationCenter.defaultCenter postNotificationName:@"OXModStage" object:@0];
    NSMutableArray *queue=[NSMutableArray array];
    for (NSString *project in projects) [queue addObject:@{@"project_id":project}];
    [self resolve:queue selected:[NSMutableDictionary dictionary] files:[NSMutableArray array]];
}
- (void)resolve:(NSMutableArray *)queue selected:(NSMutableDictionary *)selected files:(NSMutableArray *)files {
    if (!queue.count) {
        NSArray *names=[files valueForKey:@"filename"];
        if ([NSSet setWithArray:names].count!=names.count) { [self finish:OXText(@"Conflicting JAR names")]; return; }
        NSString *message=[names componentsJoinedByString:@"\n"];
        UIAlertController *alert=[UIAlertController alertControllerWithTitle:OXText(@"Mods and required libraries") message:message preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:OXText(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction *a){ [self finish:nil]; }]];
        [alert addAction:[UIAlertAction actionWithTitle:OXText(@"Install") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
            NSURL *stage=[[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
            NSError *error=nil;
            if (![NSFileManager.defaultManager createDirectoryAtURL:stage withIntermediateDirectories:NO attributes:nil error:&error]) {
                [self finish:error.localizedDescription]; return;
            }
            self.stage=stage;
            [NSNotificationCenter.defaultCenter postNotificationName:@"OXModStage" object:@1];
            [self fetch:files index:0];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    NSDictionary *dep=queue.firstObject;
    [queue removeObjectAtIndex:0];
    NSString *project=dep[@"project_id"], *pin=dep[@"version_id"];
    if (![pin isKindOfClass:NSString.class]) pin=nil;
    if (![project isKindOfClass:NSString.class]) project=nil;
    NSString *key=pin ?: project;
    if (!OXSafe(key) || [key rangeOfString:@"^[A-Za-z0-9_-]+$" options:NSRegularExpressionSearch].location==NSNotFound ||
        selected.count>=64 || queue.count>128) { [self finish:OXText(@"Invalid dependency")]; return; }
    NSString *path=pin ? [@"version/" stringByAppendingString:pin] : [NSString stringWithFormat:@"project/%@/version",project];
    NSURLComponents *c=[NSURLComponents componentsWithString:[@"https://api.modrinth.com/v2/" stringByAppendingString:path]];
    if (!pin) c.queryItems=@[[NSURLQueryItem queryItemWithName:@"loaders" value:@"[\"fabric\"]"],
        [NSURLQueryItem queryItemWithName:@"game_versions" value:[NSString stringWithFormat:@"[\"%@\"]",self.version]]];
    self.task=OXGet(c.URL,nil,^(id response,NSString *error){
        if (error) { [self finish:error]; return; }
        NSArray *rows=pin ? @[response] : response;
        NSDictionary *choice=nil;
        if ([rows isKindOfClass:NSArray.class]) for (NSDictionary *row in rows) {
            if (![row isKindOfClass:NSDictionary.class] || ![row[@"game_versions"] isKindOfClass:NSArray.class] ||
                ![row[@"loaders"] isKindOfClass:NSArray.class] || ![row[@"game_versions"] containsObject:self.version] ||
                ![row[@"loaders"] containsObject:@"fabric"] || !OXSafe(row[@"project_id"]) || !OXSafe(row[@"id"])) continue;
            if (pin && (![row[@"id"] isEqual:pin] || (project && ![row[@"project_id"] isEqual:project]))) continue;
            if (!choice || [row[@"version_type"] isEqual:@"release"]) choice=row;
            if ([row[@"version_type"] isEqual:@"release"]) break;
        }
        if (!choice) { [self finish:[OXText(@"No compatible Fabric release · ") stringByAppendingString:key]]; return; }
        NSString *pid=choice[@"project_id"];
        if (selected[pid]) {
            if (pin && ![pin isEqual:selected[pid]]) { [self finish:OXText(@"Dependency version conflict")]; return; }
            [self resolve:queue selected:selected files:files]; return;
        }
        selected[pid]=choice[@"id"];
        NSDictionary *file=nil;
        if ([choice[@"files"] isKindOfClass:NSArray.class]) for (NSDictionary *entry in choice[@"files"]) {
            if (![entry isKindOfClass:NSDictionary.class]) continue;
            if (!file || [entry[@"primary"] isEqual:@YES]) file=entry;
        }
        NSString *digest=[file[@"hashes"] isKindOfClass:NSDictionary.class] ? file[@"hashes"][@"sha512"] : nil;
        if (!OXSafe(file[@"filename"]) || ![file[@"filename"] hasSuffix:@".jar"] ||
            ![file[@"size"] isKindOfClass:NSNumber.class] || [file[@"size"] longLongValue]<=0 ||
            [file[@"size"] longLongValue]>67108864 || ![digest isKindOfClass:NSString.class] || digest.length!=128 ||
            ![file[@"url"] isKindOfClass:NSString.class] || ![[NSURL URLWithString:file[@"url"]].host isEqual:@"cdn.modrinth.com"]) {
            [self finish:OXText(@"No compatible JAR up to 64 MB.")]; return;
        }
        [files addObject:file];
        if (![choice[@"dependencies"] isKindOfClass:NSArray.class]) { [self finish:OXText(@"Invalid dependency")]; return; }
        for (NSDictionary *child in choice[@"dependencies"]) {
            if (![child isKindOfClass:NSDictionary.class]) { [self finish:OXText(@"Invalid dependency")]; return; }
            if ([child[@"dependency_type"] isEqual:@"required"]) [queue addObject:child];
        }
        [self resolve:queue selected:selected files:files];
    });
}
- (void)fetch:(NSArray *)files index:(NSUInteger)i {
    if (i<files.count) {
        NSDictionary *file=files[i];
        self.title=[NSString stringWithFormat:@"Fabric · %lu/%lu",(unsigned long)i+1,(unsigned long)files.count];
        self.task=OXGet([NSURL URLWithString:file[@"url"]],file[@"hashes"][@"sha512"],^(NSData *bytes,NSString *error){
            NSError *err=nil;
            if (error || bytes.length!=[file[@"size"] unsignedLongLongValue] ||
                ![bytes writeToURL:[self.stage URLByAppendingPathComponent:file[@"filename"]] options:NSDataWritingWithoutOverwriting error:&err]) {
                [self finish:error ?: err.localizedDescription ?: OXText(@"JAR size mismatch.")]; return;
            }
            [self fetch:files index:i+1];
        });
        return;
    }
    [NSNotificationCenter.defaultCenter postNotificationName:@"OXModStage" object:@2];
    NSString *path=self.folder.stringByStandardizingPath;
    if (![path.stringByResolvingSymlinksInPath isEqual:path]) { [self finish:OXText(@"Linked folders are unsupported")]; return; }
    NSString *failure=[OXBackup snapshot:path.stringByDeletingLastPathComponent];
    if (failure) { [self finish:failure]; return; }
    NSFileManager *fm=NSFileManager.defaultManager;
    NSError *err=nil;
    if (![fm createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:&err]) { [self finish:err.localizedDescription]; return; }
    NSMutableArray *added=[NSMutableArray array];
    for (NSDictionary *file in files) {
        NSString *name=file[@"filename"];
        NSString *dest=[path stringByAppendingPathComponent:name];
        NSString *src=[self.stage.path stringByAppendingPathComponent:name];
        if ([fm fileExistsAtPath:[dest stringByAppendingString:@".disabled"]]) { failure=name; break; }
        if ([fm fileExistsAtPath:dest]) {
            if (![[fm attributesOfItemAtPath:dest error:nil].fileType isEqual:NSFileTypeRegular] || ![fm contentsEqualAtPath:src andPath:dest]) { failure=name; break; }
            continue;
        }
        if (![fm moveItemAtPath:src toPath:dest error:&err]) { failure=err.localizedDescription; break; }
        [added addObject:dest];
    }
    if (failure) for (NSString *file in added) [fm removeItemAtPath:file error:nil];
    [self finish:failure ? [OXText(@"File conflict · ") stringByAppendingString:failure] : OXText(@"Installation complete")];
    if (!failure) { self.filter.selectedSegmentIndex=1; self.query.text=@""; [self refresh]; }
}
@end

@interface OXInstances ()
@property(nonatomic,copy) NSArray<NSString *> *names;
@end
@implementation OXInstances
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title=OXText(@"My instances");
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(addInstance)];
    self.tableView.rowHeight=68;
    self.tableView.separatorStyle=UITableViewCellSeparatorStyleNone;
    self.names=[PLProfiles.current.profiles.allKeys sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
    OXStyle(self);
}
- (NSString *)commit:(NSDictionary *)profiles selected:(NSString *)name {
    PLProfiles *p=PLProfiles.current;
    NSMutableDictionary *data=[p.profileDict mutableCopy];
    data[@"profiles"]=[profiles mutableCopy];
    data[@"selectedProfile"]=name;
    NSError *error=nil;
    NSData *json=[NSJSONSerialization dataWithJSONObject:data options:0 error:&error];
    if (!json || ![json writeToFile:p.profilePath options:NSDataWritingAtomic error:&error])
        return error.localizedDescription ?: OXText(@"Cannot save instance");
    p.profileDict=data;
    return nil;
}
- (NSString *)activate:(NSString *)name {
    NSDictionary *profiles=PLProfiles.current.profiles;
    NSDictionary *item=profiles[name];
    NSString *folder=item[@"gameDir"] ?: @".";
    if (!OXSafe(item[@"lastVersionId"]) || (![folder isEqual:@"."] && !OXSafe(folder))) return OXText(@"Invalid profile");
    return [self commit:profiles selected:name];
}
- (NSString *)createNamed:(NSString *)name {
    PLProfiles *p=PLProfiles.current;
    name=[name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!OXSafe(name) || name.length>32 || [name rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location!=NSNotFound)
        return OXText(@"Enter up to 32 characters without path separators");
    NSMutableDictionary *profiles=[p.profiles mutableCopy];
    for (NSString *key in profiles) if ([key caseInsensitiveCompare:name]==NSOrderedSame) return OXText(@"Name already in use");
    NSString *version=p.selectedProfile[@"lastVersionId"];
    if (!OXSafe(version)) return OXText(@"Select a version first");
    NSString *uid=NSUUID.UUID.UUIDString;
    NSString *folder=[@"ox-" stringByAppendingString:uid];
    NSString *path=[OXGame() stringByAppendingPathComponent:folder];
    NSFileManager *fm=NSFileManager.defaultManager;
    NSError *err=nil;
    if (![fm createDirectoryAtPath:path withIntermediateDirectories:NO attributes:nil error:&err]) return err.localizedDescription;
    for (NSString *child in @[@"saves",@"mods",@"config",@"logs",@"resourcepacks",@"screenshots"]) {
        if (![fm createDirectoryAtPath:[path stringByAppendingPathComponent:child] withIntermediateDirectories:NO attributes:nil error:&err]) {
            [fm removeItemAtPath:path error:nil]; return err.localizedDescription;
        }
    }
    profiles[name]=[@{@"name":name,@"lastVersionId":version,@"gameDir":folder,@"oxID":uid} mutableCopy];
    NSString *failure=[self commit:profiles selected:name];
    if (failure) [fm removeItemAtPath:path error:nil];
    return failure;
}
- (void)finishSelection:(NSString *)error {
    if (error) { dispatch_async(dispatch_get_main_queue(),^{ OXAlert(self,error); }); return; }
    [(LauncherNavigationController *)self.navigationController reloadProfileList];
    [self.navigationController popToRootViewControllerAnimated:YES];
}
- (void)addInstance {
    UIView *form=[[UIView alloc] initWithFrame:CGRectMake(0,0,self.tableView.bounds.size.width,64)];
    UITextField *field=[UITextField new]; field.tag=720;
    field.placeholder=OXText(@"Instance name"); field.textColor=UIColor.whiteColor;
    field.backgroundColor=OXPanel(); field.layer.cornerRadius=14;
    field.leftView=[[UIView alloc] initWithFrame:CGRectMake(0,0,16,1)];
    field.leftViewMode=UITextFieldViewModeAlways;
    field.returnKeyType=UIReturnKeyDone;
    [field addTarget:self action:@selector(commitName) forControlEvents:UIControlEventEditingDidEndOnExit];
    UIButton *add=[UIButton buttonWithType:UIButtonTypeSystem];
    [add setTitle:OXText(@"Create") forState:0]; [add setTitleColor:UIColor.whiteColor forState:0];
    [add addTarget:self action:@selector(commitName) forControlEvents:UIControlEventTouchUpInside];
    UIButton *cancel=[UIButton buttonWithType:UIButtonTypeSystem];
    [cancel setImage:[UIImage systemImageNamed:@"xmark"] forState:0];
    cancel.accessibilityLabel=OXText(@"Cancel");
    [cancel addTarget:self action:@selector(cancelName) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *line=[[UIStackView alloc] initWithArrangedSubviews:@[field,add,cancel]];
    line.spacing=10; [form addSubview:line]; line.translatesAutoresizingMaskIntoConstraints=NO;
    [NSLayoutConstraint activateConstraints:@[
        [line.leadingAnchor constraintEqualToAnchor:form.safeAreaLayoutGuide.leadingAnchor constant:12],
        [line.trailingAnchor constraintEqualToAnchor:form.safeAreaLayoutGuide.trailingAnchor constant:-12],
        [line.topAnchor constraintEqualToAnchor:form.topAnchor constant:6],
        [line.heightAnchor constraintEqualToConstant:46],
        [add.widthAnchor constraintEqualToConstant:118],[cancel.widthAnchor constraintEqualToConstant:44]
    ]];
    OXPaint(add,OXPrimary);
    self.tableView.tableHeaderView=form;
    self.title=[OXText(@"New / ") stringByAppendingString:PLProfiles.current.selectedProfile[@"lastVersionId"] ?: @""];
    [self.tableView setContentOffset:CGPointMake(0,-self.tableView.adjustedContentInset.top) animated:NO];
    [field becomeFirstResponder];
}
- (void)cancelName {
    [self.view endEditing:YES]; self.tableView.tableHeaderView=nil; self.title=OXText(@"My instances");
}
- (void)commitName {
    UITextField *field=(id)[self.tableView.tableHeaderView viewWithTag:720];
    if (!field) return;
    [field resignFirstResponder];
    [self finishSelection:[self createNamed:field.text]];
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return self.names.count; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell=[table dequeueReusableCellWithIdentifier:@"oxInstance"];
    if (!cell) {
        cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"oxInstance"];
        cell.backgroundColor=UIColor.clearColor;
        OXPlate *plate=[OXPlate new]; plate.style=OXList; cell.backgroundView=plate;
        cell.imageView.image=[UIImage systemImageNamed:@"square.stack.3d.up.fill"];
    }
    NSString *name=self.names[ip.row];
    NSDictionary *item=PLProfiles.current.profiles[name];
    cell.textLabel.text=[name isEqual:@"(Default)"]?OXText(@"Default"):name; cell.tintColor=OXAccent();
    cell.detailTextLabel.text=item[@"lastVersionId"];
    cell.detailTextLabel.textColor=UIColor.secondaryLabelColor;
    cell.accessoryType=[name isEqual:PLProfiles.current.selectedProfileName]?UITableViewCellAccessoryCheckmark:UITableViewCellAccessoryNone;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [self finishSelection:[self activate:self.names[ip.row]]];
}
@end

NSString *OXCommitProfile(NSDictionary *item) {
    PLProfiles *p=PLProfiles.current;
    if (!p.selectedProfileName || !item) return OXText(@"Select instance");
    NSMutableDictionary *all=[p.profiles mutableCopy];
    all[p.selectedProfileName]=[item mutableCopy];
    return [[OXInstances new] commit:all selected:p.selectedProfileName];
}

NSDictionary *OXManageFiles(NSDictionary *request, BOOL toggle) {
    NSString *kind=request[@"kind"];
    BOOL packs=[kind isEqual:@"resourcepacks"] || [kind isEqual:@"shaderpacks"], worlds=[kind isEqual:@"saves"];
    NSString *folder=[PLProfiles resolveKeyForCurrentProfile:@"gameDir"];
    if ((!packs && !worlds && ![kind isEqual:@"mods"]) || (!OXSafe(folder) && ![folder isEqual:@"."]) || !getenv("GAME_DIR"))
        return @{@"error":OXText(@"Invalid folder")};
    NSFileManager *fm=NSFileManager.defaultManager;
    NSString *root=OXGame().stringByResolvingSymlinksInPath;
    NSString *dir=[[root stringByAppendingPathComponent:folder] stringByStandardizingPath];
    NSString *path=[dir stringByAppendingPathComponent:kind];
    if (![path.stringByResolvingSymlinksInPath isEqual:path]) return @{@"error":OXText(@"Linked folders are unsupported")};
    NSError *err=nil;
    NSMutableDictionary *items=[NSMutableDictionary dictionary];
    if ([fm fileExistsAtPath:path]) {
        for (NSString *entry in [fm contentsOfDirectoryAtPath:path error:&err]) {
            if (!OXSafe(entry)) continue;
            NSString *full=[path stringByAppendingPathComponent:entry];
            NSString *type=[fm attributesOfItemAtPath:full error:nil].fileType;
            if (worlds) {
                if ([type isEqual:NSFileTypeDirectory] && [fm fileExistsAtPath:[full stringByAppendingPathComponent:@"level.dat"]]) items[entry]=@YES;
                continue;
            }
            if (![type isEqual:NSFileTypeRegular]) continue;
            BOOL off=[entry hasSuffix:@".disabled"];
            NSString *name=off ? entry.stringByDeletingPathExtension : entry;
            if (![name.lowercaseString hasSuffix:packs ? @".zip" : @".jar"]) continue;
            if (items[name]) return @{@"error":[OXText(@"Conflicting files: ") stringByAppendingString:name]};
            items[name]=@(!off);
        }
        if (err) return @{@"error":err.localizedDescription};
    }
    if (!toggle) return @{@"files":items};
    NSString *file=request[@"file"];
    if (worlds || !OXSafe(file) || !items[file]) return @{@"error":OXText(@"File changed. Reopen the library.")};
    BOOL enable=[request[@"enabled"] boolValue];
    if (enable==[items[file] boolValue]) return @{};
    NSString *on=[path stringByAppendingPathComponent:file], *off=[on stringByAppendingString:@".disabled"];
    if (!packs) {
        NSString *failure=[OXBackup snapshot:dir];
        if (failure) return @{@"error":failure};
    }
    if (![fm moveItemAtPath:(enable?off:on) toPath:(enable?on:off) error:&err]) return @{@"error":err.localizedDescription};
    return @{};
}
