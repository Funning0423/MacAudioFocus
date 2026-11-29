#import "MediaRemoteBridge.h"
#import <dlfcn.h>

@interface NSObject (MediaRemoteDirectSelectors)
+ (id)localOrigin;
+ (id)defaultPlayer;
+ (nullable id)localNowPlayingPlayerPath;
- (id)initWithProcessIdentifier:(int)pid bundleIdentifier:(nullable NSString *)bundleIdentifier;
- (id)initWithOrigin:(id)origin client:(id)client player:(nullable id)player;
- (id)initWithPlayerPath:(id)playerPath;
- (nullable id)client;
- (nullable id)playerPath;
- (int)processIdentifier;
- (nullable NSString *)bundleIdentifier;
- (void)sendCommand:(uint32_t)command
            options:(nullable NSDictionary *)options
              queue:(dispatch_queue_t)queue
         completion:(void (^)(id _Nullable result))completion;
@end

@implementation MediaRemoteBridge {
    void *_handle;
    Class _originClass;
    Class _clientClass;
    Class _playerClass;
    Class _playerPathClass;
    Class _requestClass;
}

+ (instancetype)shared {
    static MediaRemoteBridge *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[MediaRemoteBridge alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
        if (_handle) {
            _originClass = NSClassFromString(@"MROrigin");
            _clientClass = NSClassFromString(@"MRClient");
            _playerClass = NSClassFromString(@"MRPlayer");
            _playerPathClass = NSClassFromString(@"MRPlayerPath");
            _requestClass = NSClassFromString(@"MRNowPlayingRequest");
        }
    }
    return self;
}

- (void)sendCommand:(uint32_t)command
              toPID:(int32_t)pid
   bundleIdentifier:(nullable NSString *)bundleIdentifier
         completion:(nullable void (^)(BOOL success))completion {
    if (pid <= 0 || !_originClass || !_clientClass || !_playerPathClass || !_requestClass) {
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(NO); });
        }
        return;
    }

    NSString *cleanBid = (bundleIdentifier && bundleIdentifier.length > 0) ? bundleIdentifier : nil;

    // Verify `localNowPlayingPlayerPath` matches `(pid, cleanBid)` BEFORE sending,
    // preventing macOS 26+/27+ `mediaremoted` from routing commands to another active player.
    id globalPath = [_requestClass respondsToSelector:@selector(localNowPlayingPlayerPath)]
        ? [_requestClass localNowPlayingPlayerPath]
        : nil;
    id globalClient = globalPath ? [globalPath client] : nil;
    int32_t globalPID = globalClient ? [globalClient processIdentifier] : 0;
    NSString *globalBid = globalClient ? ([globalClient bundleIdentifier] ?: @"") : @"";

    BOOL pidMatches = (globalPID > 0 && globalPID == pid);
    BOOL bidMatches = (cleanBid != nil && globalBid.length > 0 &&
                       [globalBid caseInsensitiveCompare:cleanBid] == NSOrderedSame);
    BOOL safariWebKitMatches = (cleanBid != nil &&
                                [cleanBid.lowercaseString hasPrefix:@"com.apple.safari"] &&
                                [globalBid.lowercaseString hasPrefix:@"com.apple.webkit"]);

    if (!pidMatches && !bidMatches && !safariWebKitMatches) {
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(NO); });
        }
        return;
    }

    id localOrigin = [_originClass localOrigin];
    id defaultPlayer = _playerClass ? [_playerClass defaultPlayer] : nil;
    id client = [[_clientClass alloc] initWithProcessIdentifier:pid bundleIdentifier:cleanBid];
    id playerPath = [[_playerPathClass alloc] initWithOrigin:localOrigin client:client player:defaultPlayer];
    id req = [[_requestClass alloc] initWithPlayerPath:playerPath];
    if (!req) {
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(NO); });
        }
        return;
    }

    dispatch_queue_t workQueue = dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0);
    [req sendCommand:command options:nil queue:workQueue completion:^(id _Nullable result) {
        (void)req;
        BOOL ok = NO;
        if (result) {
            id resClient = [[result playerPath] client];
            int32_t actualPID = resClient ? [resClient processIdentifier] : 0;
            NSString *desc = [result description] ?: @"";
            BOOL noError = [desc containsString:@"error=(null)"] || ![desc containsString:@"Error"];
            ok = noError && (actualPID == 0 || actualPID == pid || actualPID == globalPID);
        }
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(ok);
            });
        }
    }];
}

@end
