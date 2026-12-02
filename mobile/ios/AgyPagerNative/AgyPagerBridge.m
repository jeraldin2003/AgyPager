#import <React/RCTBridgeModule.h>

@interface RCT_EXTERN_MODULE(AgyMdnsLocator, NSObject)
RCT_EXTERN_METHOD(locate:(NSString *)serviceID
                  timeoutMs:(nonnull NSNumber *)timeoutMs
                  resolver:(RCTPromiseResolveBlock)resolver
                  rejecter:(RCTPromiseRejectBlock)rejecter)
@end

@interface RCT_EXTERN_MODULE(AgySecureCredentialStore, NSObject)
RCT_EXTERN_METHOD(loadPairing:(RCTPromiseResolveBlock)resolver
                  rejecter:(RCTPromiseRejectBlock)rejecter)
RCT_EXTERN_METHOD(savePairing:(NSDictionary *)pairing
                  resolver:(RCTPromiseResolveBlock)resolver
                  rejecter:(RCTPromiseRejectBlock)rejecter)
RCT_EXTERN_METHOD(clearPairing:(RCTPromiseResolveBlock)resolver
                  rejecter:(RCTPromiseRejectBlock)rejecter)
RCT_EXTERN_METHOD(reserveNextSequence:(RCTPromiseResolveBlock)resolver
                  rejecter:(RCTPromiseRejectBlock)rejecter)
RCT_EXTERN_METHOD(getOrCreateDeviceId:(RCTPromiseResolveBlock)resolver
                  rejecter:(RCTPromiseRejectBlock)rejecter)
@end

@interface RCT_EXTERN_MODULE(AgyPcmAudioEngine, NSObject)
RCT_EXTERN_METHOD(playPcm:(NSArray<NSNumber *> *)samples
                  sampleRate:(nonnull NSNumber *)sampleRate
                  resolver:(RCTPromiseResolveBlock)resolver
                  rejecter:(RCTPromiseRejectBlock)rejecter)
@end

@interface RCT_EXTERN_MODULE(AgyHaptics, NSObject)
RCT_EXTERN_METHOD(trigger:(NSString *)kind)
@end

@interface RCT_EXTERN_MODULE(AgyCrypto, NSObject)
RCT_EXTERN_METHOD(hmacSha256:(NSString *)keyBase64
                  message:(NSString *)message
                  resolver:(RCTPromiseResolveBlock)resolver
                  rejecter:(RCTPromiseRejectBlock)rejecter)
@end
