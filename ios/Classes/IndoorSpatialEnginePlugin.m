#import "IndoorSpatialEnginePlugin.h"

#import <ARKit/ARKit.h>
#import <AVFoundation/AVFoundation.h>
#import <CommonCrypto/CommonDigest.h>
#import <UIKit/UIKit.h>
#import <onnxruntime/onnxruntime.h>
#import <simd/simd.h>

static NSString *const kMethodChannel = @"com.devsolux.isengine/indoor_spatial_engine";
static NSString *const kEventChannel = @"com.devsolux.isengine/indoor_spatial_engine/events";
static NSString *const kOrtVersion = @"1.30.0";

@interface IndoorSpatialEnginePlugin () <ARSessionDelegate>
@property(nonatomic, weak) NSObject<FlutterPluginRegistrar> *registrar;
@property(nonatomic, copy, nullable) FlutterEventSink eventSink;
@property(nonatomic, strong, nullable) ARSession *arSession;
@property(nonatomic, strong, nullable) ORTEnv *ortEnv;
@property(nonatomic, strong, nullable) ORTSession *ortSession;
@property(nonatomic, strong, nullable) NSDictionary *runtimeConfig;
@property(nonatomic, copy, nullable) NSString *modelSha256;
@property(nonatomic, copy, nullable) NSString *providerStatus;
@property(nonatomic) BOOL initialized;
@property(nonatomic) BOOL running;
@property(nonatomic) BOOL resumeAfterLifecyclePause;
@property(nonatomic) NSInteger arSessionEpoch;
@end

@implementation IndoorSpatialEnginePlugin

+ (void)registerWithRegistrar:(NSObject<FlutterPluginRegistrar> *)registrar {
  FlutterMethodChannel *method = [FlutterMethodChannel methodChannelWithName:kMethodChannel
                                                            binaryMessenger:registrar.messenger];
  FlutterEventChannel *events = [FlutterEventChannel eventChannelWithName:kEventChannel
                                                          binaryMessenger:registrar.messenger];
  IndoorSpatialEnginePlugin *instance = [[IndoorSpatialEnginePlugin alloc] initWithRegistrar:registrar];
  [registrar addMethodCallDelegate:instance channel:method];
  [events setStreamHandler:instance];
}

- (instancetype)initWithRegistrar:(NSObject<FlutterPluginRegistrar> *)registrar {
  self = [super init];
  if (self) {
    _registrar = registrar;
    _arSessionEpoch = 0;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self
               selector:@selector(applicationDidEnterBackground:)
                   name:UIApplicationDidEnterBackgroundNotification
                 object:nil];
    [center addObserver:self
               selector:@selector(applicationWillEnterForeground:)
                   name:UIApplicationWillEnterForegroundNotification
                 object:nil];
  }
  return self;
}

- (void)dealloc {
  [NSNotificationCenter.defaultCenter removeObserver:self];
  [self disposeRuntime];
}

- (void)handleMethodCall:(FlutterMethodCall *)call result:(FlutterResult)result {
  if ([call.method isEqualToString:@"initialize"]) {
    if (![call.arguments isKindOfClass:NSDictionary.class]) {
      result([FlutterError errorWithCode:@"modelContractMismatch"
                                 message:@"Initialization arguments must be a map."
                                 details:nil]);
      return;
    }
    [self authorizeCamera:^(BOOL allowed) {
      if (!allowed) {
        result([FlutterError errorWithCode:@"cameraPermissionDenied"
                                   message:@"Camera permission was denied."
                                   details:nil]);
        return;
      }
      NSError *error = nil;
      if (![self initializeRuntime:(NSDictionary *)call.arguments error:&error]) {
        result([self flutterErrorFromNSError:error]);
        return;
      }
      result(nil);
    }];
    return;
  }

  if ([call.method isEqualToString:@"start"]) {
    NSError *error = nil;
    if (![self startRuntime:&error]) {
      result([self flutterErrorFromNSError:error]);
    } else {
      result(nil);
    }
    return;
  }

  if ([call.method isEqualToString:@"stop"]) {
    [self stopRuntime];
    result(nil);
    return;
  }

  if ([call.method isEqualToString:@"dispose"]) {
    [self disposeRuntime];
    result(nil);
    return;
  }

  result(FlutterMethodNotImplemented);
}

- (FlutterError *)flutterErrorFromNSError:(NSError *)error {
  NSString *code = error.userInfo[@"code"] ?: @"internalError";
  return [FlutterError errorWithCode:code message:error.localizedDescription details:nil];
}

- (void)authorizeCamera:(void (^)(BOOL allowed))completion {
  AVAuthorizationStatus status = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
  if (status == AVAuthorizationStatusAuthorized) {
    completion(YES);
    return;
  }
  if (status == AVAuthorizationStatusDenied || status == AVAuthorizationStatusRestricted) {
    completion(NO);
    return;
  }
  [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo
                           completionHandler:^(BOOL granted) {
    dispatch_async(dispatch_get_main_queue(), ^{
      completion(granted);
    });
  }];
}

- (BOOL)initializeRuntime:(NSDictionary *)arguments error:(NSError **)error {
  if (self.initialized) {
    return YES;
  }
  if (![ARWorldTrackingConfiguration isSupported]) {
    return [self fail:error code:@"unsupportedDevice" message:@"ARKit world tracking is not supported on this device."];
  }

  NSDictionary *model = arguments[@"model"];
  if (![model isKindOfClass:NSDictionary.class]) {
    return [self fail:error code:@"modelContractMismatch" message:@"Missing model configuration."];
  }
  NSString *expectedOrt = [self requiredString:model key:@"expectedOnnxRuntimeVersion" error:error];
  if (!expectedOrt) return NO;
  if (![expectedOrt isEqualToString:kOrtVersion]) {
    return [self fail:error
                 code:@"modelRuntimeVersionMismatch"
              message:[NSString stringWithFormat:@"Package runtime is ONNX Runtime %@ but model expects %@.", kOrtVersion, expectedOrt]];
  }

  NSString *modelAsset = [self requiredString:model key:@"modelAssetPath" error:error];
  NSString *metadataAsset = [self requiredString:model key:@"converterMetadataAssetPath" error:error];
  NSString *contractAsset = [self requiredString:model key:@"contractAssetPath" error:error];
  NSString *expectedShaRaw = [self requiredString:model key:@"expectedSha256" error:error];
  if (!expectedShaRaw) return NO;
  NSString *expectedSha = expectedShaRaw.lowercaseString;
  NSCharacterSet *nonHex = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"] invertedSet];
  if (expectedSha.length != 64 || [expectedSha rangeOfCharacterFromSet:nonHex].location != NSNotFound) {
    return [self fail:error code:@"modelIntegrityFailed" message:@"Expected model SHA-256 must be exactly 64 hexadecimal characters."];
  }
  NSString *expectedModelId = [self requiredString:model key:@"expectedModelId" error:error];
  NSString *expectedModelVersion = [self requiredString:model key:@"expectedModelVersion" error:error];
  if (!modelAsset || !metadataAsset || !contractAsset || !expectedSha || !expectedModelId || !expectedModelVersion) return NO;

  NSString *modelPath = [self pathForFlutterAsset:modelAsset];
  if (!modelPath) {
    return [self fail:error code:@"modelMissing" message:@"Bundled model asset was not found."];
  }
  NSDictionary *metadata = [self jsonForFlutterAsset:metadataAsset
                                         failureCode:@"modelMetadataMissing"
                                               error:error];
  if (!metadata) return NO;
  NSDictionary *contract = [self jsonForFlutterAsset:contractAsset
                                         failureCode:@"modelContractMismatch"
                                               error:error];
  if (!contract) return NO;

  NSString *sha = [self sha256ForFile:modelPath error:error];
  if (!sha) return NO;
  if ([sha caseInsensitiveCompare:expectedSha] != NSOrderedSame) {
    return [self fail:error code:@"modelIntegrityFailed" message:@"Model SHA-256 does not match the approved artifact."];
  }
  NSString *metadataSha = metadata[@"output_sha256"];
  if (![metadataSha isKindOfClass:NSString.class] || [metadataSha caseInsensitiveCompare:expectedSha] != NSOrderedSame) {
    return [self fail:error code:@"modelIntegrityFailed" message:@"Converter metadata SHA-256 does not match the approved artifact."];
  }
  NSString *metadataOrt = metadata[@"onnxruntime_version"];
  if (![metadataOrt isKindOfClass:NSString.class] || ![metadataOrt isEqualToString:expectedOrt]) {
    return [self fail:error code:@"modelRuntimeVersionMismatch" message:@"Converter/runtime ONNX Runtime versions do not match."];
  }
  NSString *requestedMetadataOrt = metadata[@"requested_onnxruntime_version"];
  if (![requestedMetadataOrt isKindOfClass:NSString.class] || ![requestedMetadataOrt isEqualToString:expectedOrt]) {
    return [self fail:error code:@"modelRuntimeVersionMismatch" message:@"Converter requested/runtime ONNX Runtime versions do not match."];
  }

  if (![self validateContract:contract modelConfig:model error:error]) return NO;
  NSString *adapter = contract[@"runtime_adapter"];
  if (![adapter isKindOfClass:NSString.class] || ![adapter isEqualToString:@"lingbot_pose_v1"]) {
    return [self fail:error
                 code:@"modelContractMismatch"
              message:@"This package requires runtime_adapter=lingbot_pose_v1. The uploaded converter does not define model-specific preprocessing/output semantics; provide a verified contract and adapter before production use."];
  }

  NSError *ortError = nil;
  ORTEnv *env = [[ORTEnv alloc] initWithLoggingLevel:ORTLoggingLevelWarning error:&ortError];
  if (!env) {
    return [self fail:error code:@"modelInitializationFailed" message:ortError.localizedDescription ?: @"Failed to create ORT environment."];
  }

  ORTSessionOptions *sessionOptions = [[ORTSessionOptions alloc] initWithError:&ortError];
  if (!sessionOptions) {
    return [self fail:error code:@"modelInitializationFailed" message:ortError.localizedDescription ?: @"Failed to create ORT session options."];
  }

  BOOL coreMLOk = [sessionOptions appendCoreMLExecutionProviderWithOptionsV2:@{
    @"ModelFormat": @"MLProgram",
    @"MLComputeUnits": @"All",
    @"RequireStaticInputShapes": @"0",
    @"EnableOnSubgraphs": @"0",
  } error:&ortError];

  NSString *policy = arguments[@"providerFailurePolicy"];
  if (![policy isKindOfClass:NSString.class] ||
      (![(NSString *)policy isEqualToString:@"failClosed"] &&
       ![(NSString *)policy isEqualToString:@"allowCpuOnly"])) {
    return [self fail:error code:@"modelContractMismatch" message:@"Invalid providerFailurePolicy."];
  }
  if (!coreMLOk) {
    if (![policy isEqualToString:@"allowCpuOnly"]) {
      return [self fail:error
                   code:@"executionProviderInitializationFailed"
                message:ortError.localizedDescription ?: @"CoreML Execution Provider registration failed."];
    }
    sessionOptions = [[ORTSessionOptions alloc] initWithError:&ortError];
    if (!sessionOptions) {
      return [self fail:error code:@"modelInitializationFailed" message:ortError.localizedDescription ?: @"Failed to create CPU-only ORT session options."];
    }
    self.providerStatus = @"cpuOnlyAfterCoreMLInitializationFailure";
  } else {
    self.providerStatus = @"coreml";
  }

  ORTSession *session = [[ORTSession alloc] initWithEnv:env
                                             modelPath:modelPath
                                        sessionOptions:sessionOptions
                                                 error:&ortError];
  if (!session) {
    return [self fail:error code:@"modelInitializationFailed" message:ortError.localizedDescription ?: @"Failed to create ORT session."];
  }

  // The uploaded sources do not contain the LingBot tensor/preprocessing/state/output
  // contract required to implement inference without guessing. Validate that the
  // model and provider can initialize, then fail closed instead of fabricating
  // geometry semantics.
  session = nil;
  env = nil;
  return [self fail:error
               code:@"modelContractMismatch"
            message:@"The verified LingBot input/output/state/preprocessing contract is not present in the uploaded sources, so the native inference adapter is intentionally disabled. Add the validated contract/fixtures before enabling production inference."];
}

- (BOOL)validateContract:(NSDictionary *)contract modelConfig:(NSDictionary *)model error:(NSError **)error {
  NSString *modelId = contract[@"model_id"];
  NSString *modelVersion = contract[@"model_version"];
  if (![modelId isEqual:model[@"expectedModelId"]] || ![modelVersion isEqual:model[@"expectedModelVersion"]]) {
    return [self fail:error code:@"modelVersionMismatch" message:@"Model identity/version does not match the approved contract."];
  }
  NSArray<NSString *> *fields = @[
    @"input_contract_version",
    @"output_contract_version",
    @"state_contract_version",
    @"preprocessing_contract_version",
  ];
  NSArray<NSString *> *expectedFields = @[
    @"inputContractVersion",
    @"outputContractVersion",
    @"stateContractVersion",
    @"preprocessingContractVersion",
  ];
  for (NSUInteger index = 0; index < fields.count; index++) {
    NSNumber *actual = contract[fields[index]];
    NSNumber *expected = model[expectedFields[index]];
    if (![actual isKindOfClass:NSNumber.class] ||
        ![expected isKindOfClass:NSNumber.class] ||
        expected.integerValue <= 0 ||
        actual.integerValue != expected.integerValue) {
      return [self fail:error code:@"modelContractMismatch" message:[NSString stringWithFormat:@"%@ mismatch or invalid version.", fields[index]]];
    }
  }
  NSString *coordinates = contract[@"coordinate_semantics"];
  NSString *scale = contract[@"scale_semantics"];
  if (![coordinates isKindOfClass:NSString.class] || coordinates.length == 0 ||
      ![scale isKindOfClass:NSString.class] || scale.length == 0) {
    return [self fail:error code:@"modelContractMismatch" message:@"Coordinate and scale semantics must be explicit."];
  }
  return YES;
}

- (BOOL)startRuntime:(NSError **)error {
  if (!self.initialized) {
    return [self fail:error code:@"modelInitializationFailed" message:@"Engine must be initialized before start()."];
  }
  if (self.running) return YES;
  ARWorldTrackingConfiguration *configuration = [[ARWorldTrackingConfiguration alloc] init];
  configuration.planeDetection = ARPlaneDetectionNone;
  self.arSessionEpoch += 1;
  ARSession *session = [[ARSession alloc] init];
  session.delegate = self;
  session.delegateQueue = dispatch_queue_create("com.devsolux.isengine.arkit", DISPATCH_QUEUE_SERIAL);
  [session runWithConfiguration:configuration
                       options:(ARSessionRunOptionResetTracking | ARSessionRunOptionRemoveExistingAnchors)];
  self.arSession = session;
  self.running = YES;
  [self emitDiagnostics:@"running"];
  return YES;
}

- (void)stopRuntime {
  if (!self.running) return;
  [self.arSession pause];
  self.arSession.delegate = nil;
  self.arSession = nil;
  self.running = NO;
  [self emitDiagnostics:@"stopped"];
}

- (void)disposeRuntime {
  [self stopRuntime];
  self.ortSession = nil;
  self.ortEnv = nil;
  self.runtimeConfig = nil;
  self.modelSha256 = nil;
  self.providerStatus = nil;
  self.initialized = NO;
}

- (void)session:(ARSession *)session didUpdateFrame:(ARFrame *)frame {
  ARCamera *camera = frame.camera;
  matrix_float4x4 transform = camera.transform;
  simd_quatf quaternion = simd_quaternion(transform);
  int64_t timestampUs = (int64_t)llround(frame.timestamp * 1000000.0);
  NSString *tracking = @"stopped";
  if (camera.trackingState == ARTrackingStateNormal) {
    tracking = @"tracking";
  } else if (camera.trackingState == ARTrackingStateLimited) {
    tracking = camera.trackingStateReason == ARTrackingStateReasonRelocalizing ? @"relocalizing" : @"limited";
  }

  NSDictionary *pose = @{
    @"position": @[@(transform.columns[3].x), @(transform.columns[3].y), @(transform.columns[3].z)],
    @"orientation": @[@(quaternion.vector.x), @(quaternion.vector.y), @(quaternion.vector.z), @(quaternion.vector.w)],
    @"timestampUs": @(timestampUs),
    @"sessionEpoch": @(self.arSessionEpoch),
    @"frameId": [NSString stringWithFormat:@"ar:%ld", (long)self.arSessionEpoch],
  };
  [self emit:@{
    @"type": @"arSample",
    @"pose": pose,
    @"trackingState": tracking,
  }];
}

- (void)sessionWasInterrupted:(ARSession *)session {
  [self emit:@{
    @"type": @"loss",
    @"reason": @"arTrackingLost",
    @"message": @"ARKit session interrupted.",
  }];
}

- (void)sessionInterruptionEnded:(ARSession *)session {
  if (self.running) {
    self.arSessionEpoch += 1;
    [self emit:@{
      @"type": @"loss",
      @"reason": @"sessionRestarted",
      @"message": @"ARKit interruption ended; fresh localization evidence is required.",
    }];
  }
}

- (void)session:(ARSession *)session didFailWithError:(NSError *)error {
  [self emit:@{
    @"type": @"loss",
    @"reason": @"arTrackingLost",
    @"message": error.localizedDescription ?: @"ARKit session failed.",
  }];
}

- (void)applicationDidEnterBackground:(NSNotification *)notification {
  if (self.running) {
    self.resumeAfterLifecyclePause = YES;
    [self stopRuntime];
  }
}

- (void)applicationWillEnterForeground:(NSNotification *)notification {
  if (!self.resumeAfterLifecyclePause) return;
  self.resumeAfterLifecyclePause = NO;
  NSError *error = nil;
  if (![self startRuntime:&error]) {
    [self emit:@{
      @"type": @"loss",
      @"reason": @"sessionRestarted",
      @"message": error.localizedDescription ?: @"Unable to restart ARKit session.",
    }];
  } else {
    [self emit:@{
      @"type": @"loss",
      @"reason": @"sessionRestarted",
      @"message": @"ARKit resumed with a new session epoch.",
    }];
  }
}

- (FlutterError *_Nullable)onListenWithArguments:(id)arguments eventSink:(FlutterEventSink)events {
  self.eventSink = events;
  return nil;
}

- (FlutterError *_Nullable)onCancelWithArguments:(id)arguments {
  self.eventSink = nil;
  return nil;
}

- (void)emit:(NSDictionary *)event {
  FlutterEventSink sink = self.eventSink;
  if (!sink) return;
  dispatch_async(dispatch_get_main_queue(), ^{
    FlutterEventSink current = self.eventSink;
    if (current) current(event);
  });
}

- (void)emitDiagnostics:(NSString *)state {
  if (!self.runtimeConfig) return;
  NSDictionary *model = self.runtimeConfig[@"model"];
  [self emit:@{
    @"type": @"diagnostics",
    @"platform": @"ios",
    @"arCapability": @"ARKit",
    @"modelVersion": model[@"expectedModelVersion"] ?: @"",
    @"modelSha256": self.modelSha256 ?: @"",
    @"onnxRuntimeVersion": kOrtVersion,
    @"preferredExecutionProvider": @"CoreML",
    @"providerInitialization": self.providerStatus ?: state,
    @"arSessionEpoch": @(self.arSessionEpoch),
  }];
}

- (NSString *_Nullable)pathForFlutterAsset:(NSString *)assetPath {
  NSString *key = [self.registrar lookupKeyForAsset:assetPath];
  if (!key) return nil;
  return [NSBundle.mainBundle pathForResource:key ofType:nil];
}

- (NSDictionary *_Nullable)jsonForFlutterAsset:(NSString *)assetPath
                                      failureCode:(NSString *)failureCode
                                            error:(NSError **)error {
  NSString *path = [self pathForFlutterAsset:assetPath];
  if (!path) {
    [self fail:error
          code:failureCode
       message:[NSString stringWithFormat:@"Missing JSON asset: %@", assetPath]];
    return nil;
  }
  NSError *readError = nil;
  NSData *data = [NSData dataWithContentsOfFile:path options:0 error:&readError];
  if (!data) {
    [self fail:error
          code:failureCode
       message:[NSString stringWithFormat:@"Unable to read JSON asset %@: %@",
                                                 assetPath,
                                                 readError.localizedDescription ?: @"unknown read error"]];
    return nil;
  }
  NSError *jsonError = nil;
  id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
  if (![json isKindOfClass:NSDictionary.class]) {
    [self fail:error
          code:failureCode
       message:[NSString stringWithFormat:@"Invalid JSON object in %@: %@",
                                                 assetPath,
                                                 jsonError.localizedDescription ?: @"root must be an object"]];
    return nil;
  }
  return (NSDictionary *)json;
}

- (NSString *_Nullable)sha256ForFile:(NSString *)path error:(NSError **)error {
  NSInputStream *stream = [NSInputStream inputStreamWithFileAtPath:path];
  if (!stream) {
    [self fail:error code:@"modelMissing" message:@"Unable to open model artifact."];
    return nil;
  }
  CC_SHA256_CTX context;
  CC_SHA256_Init(&context);
  [stream open];
  uint8_t buffer[1024 * 1024];
  while (YES) {
    NSInteger read = [stream read:buffer maxLength:sizeof(buffer)];
    if (read < 0) {
      [stream close];
      [self fail:error code:@"modelIntegrityFailed" message:@"Unable to hash model artifact."];
      return nil;
    }
    if (read == 0) break;
    CC_SHA256_Update(&context, buffer, (CC_LONG)read);
  }
  [stream close];
  unsigned char digest[CC_SHA256_DIGEST_LENGTH];
  CC_SHA256_Final(digest, &context);
  NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
  for (NSUInteger index = 0; index < CC_SHA256_DIGEST_LENGTH; index++) {
    [hex appendFormat:@"%02x", digest[index]];
  }
  return hex;
}

- (NSString *_Nullable)requiredString:(NSDictionary *)dictionary key:(NSString *)key error:(NSError **)error {
  id value = dictionary[key];
  if (![value isKindOfClass:NSString.class] || [(NSString *)value length] == 0) {
    [self fail:error code:@"modelContractMismatch" message:[NSString stringWithFormat:@"Missing or invalid field: %@", key]];
    return nil;
  }
  return (NSString *)value;
}

- (BOOL)fail:(NSError **)error code:(NSString *)code message:(NSString *)message {
  if (error) {
    *error = [NSError errorWithDomain:@"com.devsolux.isengine"
                                 code:1
                             userInfo:@{
      NSLocalizedDescriptionKey: message,
      @"code": code,
    }];
  }
  return NO;
}

@end
