#import <Foundation/Foundation.h>

@interface RFBonjour : NSObject
- (instancetype)initWithIdentity:(NSDictionary *)identity event:(void (^)(NSDictionary *))event;
- (void)setEveryone:(BOOL)everyone;
- (void)refresh;
- (void)stop;
@end
