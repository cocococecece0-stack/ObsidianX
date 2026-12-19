#import <UIKit/UIKit.h>
@interface OXCatalog : UITableViewController
@end
@interface OXMods : UITableViewController
@property(nonatomic) BOOL optimize;
@end

@interface OXInstances : UITableViewController
- (NSString *)createNamed:(NSString *)name;
- (NSString *)activate:(NSString *)name;
@end
