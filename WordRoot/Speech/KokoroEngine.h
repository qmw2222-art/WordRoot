#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
/// The Kokoro speech model on the phone's processor. It returns samples and plays nothing.
/// One call at a time: the caller keeps it on one queue.
@interface KokoroEngine : NSObject
- (nullable instancetype)initWithModelAt:(NSString *)path error:(NSError **)error;
/// 24 kHz mono float samples of a text given as 64-bit token numbers, in the voice of a 256-float style.
- (nullable NSData *)samplesForTokens:(NSData *)tokens style:(NSData *)style speed:(float)speed error:(NSError **)error;
@end
NS_ASSUME_NONNULL_END
