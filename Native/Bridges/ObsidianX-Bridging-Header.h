#import <Foundation/Foundation.h>
#import <QuartzCore/CAMetalLayer.h>

NS_ASSUME_NONNULL_BEGIN
// nil means successful return from the Java main method.
FOUNDATION_EXPORT NSString * _Nullable OXLaunchJava(NSURL *home, NSURL *game, NSArray<NSString *> *arguments);
FOUNDATION_EXPORT uint64_t OXFootprint(void);

@interface OXSurface : NSObject
@property(nonatomic, readonly) uint64_t swaps;
- (nullable NSString *)start:(CAMetalLayer *)layer backend:(NSString *)backend NS_SWIFT_NAME(start(_:backend:));
- (BOOL)drawX:(float)x y:(float)y action:(BOOL)action NS_SWIFT_NAME(draw(x:y:action:));
- (BOOL)present;
- (void)stop;
@end
NS_ASSUME_NONNULL_END
