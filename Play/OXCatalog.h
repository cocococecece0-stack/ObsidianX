#import <UIKit/UIKit.h>
NSDictionary *OXResolveLibraries(NSArray *libraries, NSProgress *progress);
@interface OXCatalog : UITableViewController
@end

@interface OXInstances : UITableViewController
- (NSString *)createNamed:(NSString *)name;
- (NSString *)adopt:(NSString *)uid version:(NSString *)version;
- (NSString *)activate:(NSString *)name;
@end
