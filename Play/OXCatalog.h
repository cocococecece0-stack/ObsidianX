#import <UIKit/UIKit.h>
@interface OXCatalog : UITableViewController
@end
@interface OXMods : UITableViewController
@end

@interface OXInstances : UITableViewController
- (NSString *)createNamed:(NSString *)name;
- (NSString *)activate:(NSString *)name;
@end
