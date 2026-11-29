#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface MediaRemoteBridge : NSObject

+ (instancetype)shared NS_SWIFT_NAME(shared());

/// Sends exact Play (0) or Pause (1) command to a specific application identified by its main PID and bundle identifier,
/// strictly verifying `localNowPlayingPlayerPath` first so commands never bounce to another app.
/// Requires ZERO macOS TCC privacy permissions.
- (void)sendCommand:(uint32_t)command
              toPID:(int32_t)pid
   bundleIdentifier:(nullable NSString *)bundleIdentifier
         completion:(nullable void (^)(BOOL success))completion NS_SWIFT_NAME(sendCommand(_:toPID:bundleIdentifier:completion:));

@end

NS_ASSUME_NONNULL_END
