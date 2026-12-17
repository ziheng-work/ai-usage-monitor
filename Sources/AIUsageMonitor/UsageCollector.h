#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface UsageSnapshot : NSObject
@property (nonatomic, copy) NSDictionary *payload;
@property (nonatomic, copy) NSString *menuBarTitle;
@end

@interface UsageCollector : NSObject
+ (UsageSnapshot *)collectSnapshot;
@end

NS_ASSUME_NONNULL_END
