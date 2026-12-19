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

static NSString *OXAvailableName(NSDictionary *profiles, NSString *version) {
    NSArray<NSString *> *parts=[version componentsSeparatedByString:@"-"];
    NSString *base=[@"Vanilla " stringByAppendingString:version];
    if ([version hasPrefix:@"fabric-loader-"] || [version hasPrefix:@"quilt-loader-"]) {
        base=[NSString stringWithFormat:@"%@ %@",[version hasPrefix:@"fabric"] ? @"Fabric" : @"Quilt",parts.lastObject];
    } else if ([version hasPrefix:@"neoforge-"]) {
        NSArray *v=[parts.lastObject componentsSeparatedByString:@"."];
        if (v.count>=2) base=[NSString stringWithFormat:@"NeoForge 1.%@%@",v[0],[v[1] isEqual:@"0"] ? @"" : [@"." stringByAppendingString:v[1]]];
    } else if ([version containsString:@"-forge-"]) base=[@"Forge " stringByAppendingString:parts.firstObject];
    NSString *name=base;
    for (int i=2;profiles[name];i++) name=[NSString stringWithFormat:@"%@ (%d)",base,i];
    return name;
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
    NSString *folder = [@"ox-" stringByAppendingString:identifier];
    NSString *name = OXAvailableName(profiles,identifier);
    for (NSString *key in profiles) {
        if (![profiles[key][@"gameDir"] isEqual:folder]) continue;
        if (![profiles[key][@"lastVersionId"] isEqual:identifier]) { OXAlert(self,OXText(@"Profile already exists.")); return; }
        name=key; break;
    }
    if (!profiles[name]) {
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
- (NSString *)adopt:(NSString *)uid version:(NSString *)version {
    if (![[NSUUID alloc] initWithUUIDString:uid] || !OXSafe(version)) return OXText(@"Invalid profile");
    NSString *folder=[@"ox-" stringByAppendingString:uid];
    NSString *path=[OXGame().stringByResolvingSymlinksInPath stringByAppendingPathComponent:folder];
    BOOL directory=NO;
    if (![path isEqual:path.stringByResolvingSymlinksInPath] || ![NSFileManager.defaultManager fileExistsAtPath:path isDirectory:&directory] || !directory) return OXText(@"Invalid profile");
    NSMutableDictionary *profiles=[PLProfiles.current.profiles mutableCopy];
    NSString *name=OXAvailableName(profiles,version);
    if (!profiles || profiles[name]) return OXText(@"Name already in use");
    profiles[name]=[@{@"name":name,@"lastVersionId":version,@"gameDir":folder,@"oxID":uid} mutableCopy];
    return [self commit:profiles selected:name];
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
                if ([type isEqual:NSFileTypeDirectory] && ([fm fileExistsAtPath:[full stringByAppendingPathComponent:@"level.dat"]] || [fm fileExistsAtPath:[full stringByAppendingPathComponent:@"level.dat_old"]])) items[entry]=@YES;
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

// Called only on the preflight queue. Bound each request and never trust a mirror for hashes.
static NSData *OXMavenRead(NSURL *url, NSProgress *progress) {
    if (OXInt(@"ox.cacheOnly",0) || progress.cancelled) return nil;
    NSMutableURLRequest *req=[NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:10];
    req.allowsCellularAccess=!OXInt(@"ox.wifi",0);
    dispatch_semaphore_t done=dispatch_semaphore_create(0);
    __block NSData *value=nil;
    NSURLSessionDataTask *task=[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData *data,NSURLResponse *r,NSError *e){
        if (!e && [(NSHTTPURLResponse *)r statusCode]==200 && [r.URL.scheme isEqual:@"https"] &&
            [r.URL.host isEqual:url.host] && data.length<=67108864) value=data;
        dispatch_semaphore_signal(done);
    }];
    [task resume];
    for (int n=0;n<60 && !progress.cancelled;n++)
        if (!dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,250*NSEC_PER_MSEC))) return value;
    [task cancel];
    return nil;
}
static NSString *OXSHA1(NSData *bytes) {
    if (!bytes.length || bytes.length>67108864) return nil;
    unsigned char raw[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1(bytes.bytes,(CC_LONG)bytes.length,raw);
    NSMutableString *s=[NSMutableString string];
    for(int i=0;i<CC_SHA1_DIGEST_LENGTH;i++) [s appendFormat:@"%02x",raw[i]];
    return s;
}
static BOOL OXHashValid(NSString *hash) {
    return [hash isKindOfClass:NSString.class] && hash.length==40 &&
        [hash rangeOfString:@"^[0-9a-fA-F]{40}$" options:NSRegularExpressionSearch].length;
}
NSDictionary *OXResolveLibraries(NSArray *libraries,NSProgress *progress) {
    NSString *base=[OXGame().stringByResolvingSymlinksInPath stringByAppendingPathComponent:@"libraries"];
    for (NSMutableDictionary *lib in libraries) @autoreleasepool {
        if (progress.cancelled || [lib[@"skip"] boolValue]) continue;
        NSDictionary *artifact=lib[@"downloads"][@"artifact"];
        NSString *rel=artifact[@"path"], *link=artifact[@"url"];
        if (!artifact && [lib[@"url"] length]) {
            NSArray *a=[lib[@"name"] componentsSeparatedByString:@":"];
            if (a.count<3) continue;
            rel=[NSString stringWithFormat:@"%@/%@/%@/%@-%@%@.jar",[a[0] stringByReplacingOccurrencesOfString:@"." withString:@"/"],a[1],a[2],a[1],a[2],a.count>3? [@"-" stringByAppendingString:a[3]] : @""];
            NSString *prefix=lib[@"url"];
            link=[prefix stringByAppendingFormat:@"%@%@",[prefix hasSuffix:@"/"] ? @"" : @"/",rel];
        }
        if (!link.length || !rel.length) continue;
        NSArray *urls=OXRepositories([NSURL URLWithString:link]);
        if (!urls.count) continue;
        NSString *path=[base stringByAppendingPathComponent:rel];
        if (![path.stringByResolvingSymlinksInPath isEqual:path] || [rel containsString:@".."] || [rel hasPrefix:@"/"]) return @{@"error":OXText(@"Invalid folder")};
        NSString *key=[@"ox.sha1." stringByAppendingString:link];
        NSString *hash=OXIntermediaryPin(rel) ?: artifact[@"sha1"] ?: lib[@"sha1"] ?: [lib[@"checksums"] firstObject] ?: [NSUserDefaults.standardUserDefaults stringForKey:key];
        if (!OXHashValid(hash)) {
            for (NSURL *u in urls) {
                if ([u.host isEqual:@"bmclapi2.bangbang93.com"]) continue;
                NSData *pin=OXMavenRead([u URLByAppendingPathExtension:@"sha1"],progress);
                if (!pin) continue;
                NSString *s=[[NSString alloc] initWithData:pin encoding:NSUTF8StringEncoding];
                hash=[s componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].firstObject;
                if (OXHashValid(hash)) { [NSUserDefaults.standardUserDefaults setObject:hash forKey:key]; break; }
            }
        }
        if (!OXHashValid(hash)) return @{@"error":OXText(@"Missing trusted checksum"),@"file":rel.lastPathComponent};
        hash=hash.lowercaseString;
        if (![OXSHA1([NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil]) isEqual:hash]) {
            BOOL found=NO;
            for (NSURL *u in [urls arrayByAddingObject:urls.firstObject]) {
                NSData *bytes=OXMavenRead(u,progress);
                if (![OXSHA1(bytes) isEqual:hash]) continue;
                if (![NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil]) break;
                found=[bytes writeToFile:path atomically:YES];
                if (found) break;
            }
            if (!found) return @{@"error":OXText(@"Library download failed"),@"file":rel.lastPathComponent,@"path":path,@"hash":hash};
        }
        if ([lib isKindOfClass:NSMutableDictionary.class])
            lib[@"downloads"]=@{@"artifact":@{@"url":link,@"path":rel,@"sha1":hash}};
    }
    return nil;
}
