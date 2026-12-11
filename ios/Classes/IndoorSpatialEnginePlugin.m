#import "IndoorSpatialEnginePlugin.h"

#import <ARKit/ARKit.h>
#import <AVFoundation/AVFoundation.h>
#import <CommonCrypto/CommonDigest.h>
#import <UIKit/UIKit.h>
#import <onnxruntime/onnxruntime.h>
#import <simd/simd.h>

static NSString *const kMethodChannel = @"com.devsolux.isengine/indoor_spatial_engine";
static NSString *const kEventChannel = @"com.devsolux.isengine/indoor_spatial_engine/events";
static NSString *const kErrorDomain = @"com.devsolux.isengine";
static NSString *const kRuntimeAdapter = @"lingbot_pose_v1";
static const NSUInteger kHashChunkBytes = 1024 * 1024;

#pragma mark - Validation helpers (thread-safe, no plugin state)

static BOOL ISEFail(NSError **error, NSString *code, NSString *message) {
  if (error) {
    *error = [NSError errorWithDomain:kErrorDomain
                                 code:1
                             userInfo:@{NSLocalizedDescriptionKey : message, @"code" : code}];
  }
  return NO;
}

/// The value if it is a string with non-whitespace content, otherwise nil.
static NSString *_Nullable ISENonBlankString(id _Nullable value) {
  if (![value isKindOfClass:NSString.class]) return nil;
  NSString *string = value;
  NSCharacterSet *whitespace = NSCharacterSet.whitespaceAndNewlineCharacterSet;
  return [string stringByTrimmingCharactersInSet:whitespace].length > 0 ? string : nil;
}

/// YES for integral JSON/codec numbers. Booleans and floating-point values are rejected so that
/// `true` or `1.5` can never satisfy an integer contract version.
static BOOL ISEReadInteger(id _Nullable value, NSInteger *result) {
  if (![value isKindOfClass:NSNumber.class]) return NO;
  if (value == (__bridge id)kCFBooleanTrue || value == (__bridge id)kCFBooleanFalse) return NO;
  const char *type = [(NSNumber *)value objCType];
  if (strlen(type) != 1 || strchr("cislqCISLQ", type[0]) == NULL) return NO;
  *result = [(NSNumber *)value integerValue];
  return YES;
}

static NSArray<NSArray<NSString *> *> *ISEContractVersionFields(void) {
  // Contract key, configuration key.
  return @[
    @[ @"input_contract_version", @"inputContractVersion" ],
    @[ @"output_contract_version", @"outputContractVersion" ],
    @[ @"state_contract_version", @"stateContractVersion" ],
    @[ @"preprocessing_contract_version", @"preprocessingContractVersion" ],
  ];
}

static NSDictionary *_Nullable ISEReadJSONObject(NSString *path, NSString *code, NSError **error) {
  NSError *readError = nil;
  NSData *data = [NSData dataWithContentsOfFile:path options:0 error:&readError];
  if (!data) {
    ISEFail(error, code,
            [NSString stringWithFormat:@"Unable to read JSON asset %@: %@", path.lastPathComponent,
                                       readError.localizedDescription ?: @"unknown read error"]);
    return nil;
  }
  NSError *jsonError = nil;
  id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
  if (![json isKindOfClass:NSDictionary.class]) {
    ISEFail(error, code,
            [NSString stringWithFormat:@"Invalid JSON object in %@: %@", path.lastPathComponent,
                                       jsonError.localizedDescription ?: @"root must be an object"]);
    return nil;
  }
  return json;
}

/// Streams the file through SHA-256 in heap-allocated chunks.
static NSString *_Nullable ISESha256(NSString *path, NSError **error) {
  NSError *openError = nil;
  NSFileHandle *handle = [NSFileHandle fileHandleForReadingFromURL:[NSURL fileURLWithPath:path]
                                                             error:&openError];
  if (!handle) {
    ISEFail(error, @"modelMissing", @"Unable to open the model artifact.");
    return nil;
  }
  CC_SHA256_CTX context;
  CC_SHA256_Init(&context);
  BOOL finished = NO;
  BOOL failed = NO;
  while (!finished && !failed) {
    @autoreleasepool {
      NSError *readError = nil;
      NSData *chunk = [handle readDataUpToLength:kHashChunkBytes error:&readError];
      if (!chunk) {
        failed = YES;
      } else if (chunk.length == 0) {
        finished = YES;
      } else {
        CC_SHA256_Update(&context, chunk.bytes, (CC_LONG)chunk.length);
      }
    }
  }
  [handle closeAndReturnError:nil];
  if (failed) {
    ISEFail(error, @"modelIntegrityFailed", @"Unable to hash the model artifact.");
    return nil;
  }
  unsigned char digest[CC_SHA256_DIGEST_LENGTH];
  CC_SHA256_Final(digest, &context);
  NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
  for (NSUInteger index = 0; index < CC_SHA256_DIGEST_LENGTH; index++) {
    [hex appendFormat:@"%02x", digest[index]];
  }
  return hex;
}

#pragma mark - Model request

/// A fully parsed initialization request with asset paths resolved on the main thread.
@interface ISEModelRequest : NSObject
@property(nonatomic, copy) NSString *modelPath;
@property(nonatomic, copy) NSString *metadataPath;
@property(nonatomic, copy) NSString *contractPath;
@property(nonatomic, copy) NSString *expectedModelId;
@property(nonatomic, copy) NSString *expectedModelVersion;
@property(nonatomic, copy) NSString *expectedSha256;
@property(nonatomic, copy) NSString *expectedOnnxRuntimeVersion;
@property(nonatomic, copy) NSDictionary<NSString *, NSNumber *> *expectedContractVersions;
@property(nonatomic) BOOL allowCpuOnly;
@end

@implementation ISEModelRequest
@end

/// Validates converter metadata, the semantic contract, the model bytes, and the ONNX Runtime
/// session. Runs off the main thread and touches no plugin state.
static BOOL ISEValidateArtifact(ISEModelRequest *request, NSError **error) {
  NSString *linkedOrt = ORTVersion();
  if (![linkedOrt isEqualToString:request.expectedOnnxRuntimeVersion]) {
    return ISEFail(error, @"modelRuntimeVersionMismatch",
                   [NSString stringWithFormat:@"Linked ONNX Runtime is %@ but the model expects %@.",
                                              linkedOrt ?: @"unknown",
                                              request.expectedOnnxRuntimeVersion]);
  }

  NSDictionary *metadata = ISEReadJSONObject(request.metadataPath, @"modelMetadataMissing", error);
  if (!metadata) return NO;
  NSDictionary *contract = ISEReadJSONObject(request.contractPath, @"modelContractMismatch", error);
  if (!contract) return NO;

  NSString *metadataSha = ISENonBlankString(metadata[@"output_sha256"]);
  if (![metadataSha.lowercaseString isEqualToString:request.expectedSha256]) {
    return ISEFail(error, @"modelIntegrityFailed",
                   @"Converter metadata SHA-256 does not match the approved artifact.");
  }
  if (![metadata[@"onnxruntime_version"] isEqual:request.expectedOnnxRuntimeVersion] ||
      ![metadata[@"requested_onnxruntime_version"] isEqual:request.expectedOnnxRuntimeVersion]) {
    return ISEFail(error, @"modelRuntimeVersionMismatch",
                   @"Converter and runtime ONNX Runtime versions do not match.");
  }

  if (![contract[@"model_id"] isEqual:request.expectedModelId] ||
      ![contract[@"model_version"] isEqual:request.expectedModelVersion]) {
    return ISEFail(error, @"modelVersionMismatch",
                   @"Model identity/version does not match the approved contract.");
  }
  for (NSArray<NSString *> *field in ISEContractVersionFields()) {
    NSInteger actual = 0;
    if (!ISEReadInteger(contract[field[0]], &actual) ||
        actual != request.expectedContractVersions[field[0]].integerValue) {
      return ISEFail(error, @"modelContractMismatch",
                     [NSString stringWithFormat:@"%@ mismatch or invalid version.", field[0]]);
    }
  }
  if (!ISENonBlankString(contract[@"coordinate_semantics"]) ||
      !ISENonBlankString(contract[@"scale_semantics"])) {
    return ISEFail(error, @"modelContractMismatch",
                   @"Coordinate and scale semantics must be explicit.");
  }
  if (![contract[@"runtime_adapter"] isEqual:kRuntimeAdapter]) {
    return ISEFail(error, @"modelContractMismatch",
                   @"This package requires runtime_adapter=lingbot_pose_v1.");
  }

  NSString *sha = ISESha256(request.modelPath, error);
  if (!sha) return NO;
  if (![sha isEqualToString:request.expectedSha256]) {
    return ISEFail(error, @"modelIntegrityFailed",
                   @"Model SHA-256 does not match the approved artifact.");
  }

  NSError *ortError = nil;
  ORTEnv *env = [[ORTEnv alloc] initWithLoggingLevel:ORTLoggingLevelWarning error:&ortError];
  if (!env) {
    return ISEFail(error, @"modelInitializationFailed",
                   ortError.localizedDescription ?: @"Failed to create the ORT environment.");
  }
  ORTSessionOptions *options = [[ORTSessionOptions alloc] initWithError:&ortError];
  if (!options) {
    return ISEFail(error, @"modelInitializationFailed",
                   ortError.localizedDescription ?: @"Failed to create ORT session options.");
  }
  BOOL coreMLRegistered = [options appendCoreMLExecutionProviderWithOptionsV2:@{
    @"ModelFormat" : @"MLProgram",
    @"MLComputeUnits" : @"All",
    @"RequireStaticInputShapes" : @"0",
    @"EnableOnSubgraphs" : @"0",
  }
                                                                         error:&ortError];
  if (!coreMLRegistered) {
    if (!request.allowCpuOnly) {
      return ISEFail(error, @"executionProviderInitializationFailed",
                     ortError.localizedDescription ?: @"CoreML execution provider registration failed.");
    }
    options = [[ORTSessionOptions alloc] initWithError:&ortError];
    if (!options) {
      return ISEFail(error, @"modelInitializationFailed",
                     ortError.localizedDescription ?: @"Failed to create CPU-only ORT session options.");
    }
  }
  ORTSession *session = [[ORTSession alloc] initWithEnv:env
                                              modelPath:request.modelPath
                                         sessionOptions:options
                                                  error:&ortError];
  if (!session) {
    return ISEFail(error, @"modelInitializationFailed",
                   ortError.localizedDescription ?: @"Failed to create the ORT session.");
  }

  // The verified LingBot tensor/preprocessing/state/output contract is not part of this
  // repository, so the native inference adapter stays disabled. The artifact, contract, and ORT
  // session are validated above; fail closed instead of fabricating geometry semantics.
  return ISEFail(error, @"modelContractMismatch",
                 @"The verified LingBot input/output/state/preprocessing contract is not present, "
                 @"so the native inference adapter is intentionally disabled. Add the validated "
                 @"contract/fixtures before enabling production inference.");
}

#pragma mark - Plugin

@interface IndoorSpatialEnginePlugin () <ARSessionDelegate, FlutterSceneLifeCycleDelegate>
@property(nonatomic, weak) NSObject<FlutterPluginRegistrar> *registrar;
@property(nonatomic, strong) FlutterEventChannel *eventChannel;
@property(nonatomic, strong) dispatch_queue_t validationQueue;
@property(nonatomic, copy, nullable) FlutterEventSink eventSink;
@property(nonatomic, strong, nullable) ARSession *arSession;
@property(nonatomic, copy, nullable) NSString *modelVersion;
@property(nonatomic, copy, nullable) NSString *modelSha256;
@property(nonatomic, copy, nullable) NSString *providerStatus;
@property(nonatomic) BOOL initialized;
@property(nonatomic) BOOL running;
@property(nonatomic) BOOL resumeAfterBackground;
@property(nonatomic) NSInteger arSessionEpoch;
@end

// Threading: method calls, ARKit delegate callbacks (main delegate queue), and scene lifecycle
// callbacks all run on the main thread, which also owns every property below. Only artifact
// validation runs on `validationQueue`, and it touches no plugin state.
@implementation IndoorSpatialEnginePlugin

+ (void)registerWithRegistrar:(NSObject<FlutterPluginRegistrar> *)registrar {
  FlutterMethodChannel *methodChannel =
      [FlutterMethodChannel methodChannelWithName:kMethodChannel
                                  binaryMessenger:registrar.messenger];
  FlutterEventChannel *eventChannel =
      [FlutterEventChannel eventChannelWithName:kEventChannel binaryMessenger:registrar.messenger];
  IndoorSpatialEnginePlugin *instance =
      [[IndoorSpatialEnginePlugin alloc] initWithRegistrar:registrar eventChannel:eventChannel];
  [registrar addMethodCallDelegate:instance channel:methodChannel];
  [registrar addSceneDelegate:instance];
  [eventChannel setStreamHandler:instance];
  // Publishing lets the engine call detachFromEngineForRegistrar: when it is destroyed.
  [registrar publish:instance];
}

- (instancetype)initWithRegistrar:(NSObject<FlutterPluginRegistrar> *)registrar
                     eventChannel:(FlutterEventChannel *)eventChannel {
  self = [super init];
  if (self) {
    _registrar = registrar;
    _eventChannel = eventChannel;
    dispatch_queue_attr_t attributes = dispatch_queue_attr_make_with_qos_class(
        DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0);
    _validationQueue = dispatch_queue_create("com.devsolux.isengine.validation", attributes);
  }
  return self;
}

- (void)dealloc {
  // Never leave the camera running; no events are emitted from dealloc.
  _arSession.delegate = nil;
  [_arSession pause];
}

- (void)detachFromEngineForRegistrar:(NSObject<FlutterPluginRegistrar> *)registrar {
  [self.eventChannel setStreamHandler:nil];
  self.eventSink = nil;
  [self teardownRuntime];
}

#pragma mark Method calls

- (void)handleMethodCall:(FlutterMethodCall *)call result:(FlutterResult)result {
  if ([call.method isEqualToString:@"initialize"]) {
    [self handleInitialize:call.arguments result:result];
  } else if ([call.method isEqualToString:@"start"]) {
    NSError *error = nil;
    result([self startRuntime:&error] ? nil : [self flutterErrorFromNSError:error]);
  } else if ([call.method isEqualToString:@"stop"]) {
    [self stopRuntime];
    result(nil);
  } else if ([call.method isEqualToString:@"dispose"]) {
    [self teardownRuntime];
    result(nil);
  } else {
    result(FlutterMethodNotImplemented);
  }
}

- (void)handleInitialize:(id)arguments result:(FlutterResult)result {
  if (![arguments isKindOfClass:NSDictionary.class]) {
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
    // Always start from a clean state: after a Dart hot restart the native runtime may still
    // hold a previous configuration.
    [self teardownRuntime];
    NSError *error = nil;
    ISEModelRequest *request = [self requestFromArguments:arguments error:&error];
    if (!request) {
      result([self flutterErrorFromNSError:error]);
      return;
    }
    dispatch_async(self.validationQueue, ^{
      NSError *validationError = nil;
      // Fails closed until a verified model adapter exists (see ISEValidateArtifact).
      ISEValidateArtifact(request, &validationError);
      dispatch_async(dispatch_get_main_queue(), ^{
        result([self flutterErrorFromNSError:validationError]);
      });
    });
  }];
}

- (FlutterError *)flutterErrorFromNSError:(nullable NSError *)error {
  NSString *code = error.userInfo[@"code"] ?: @"internalError";
  NSString *message = error.localizedDescription ?: @"Initialization did not complete.";
  return [FlutterError errorWithCode:code message:message details:nil];
}

- (void)authorizeCamera:(void (^)(BOOL allowed))completion {
  AVAuthorizationStatus status =
      [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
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

- (nullable ISEModelRequest *)requestFromArguments:(NSDictionary *)arguments
                                             error:(NSError **)error {
  if (![ARWorldTrackingConfiguration isSupported]) {
    ISEFail(error, @"unsupportedDevice", @"ARKit world tracking is not supported on this device.");
    return nil;
  }
  NSDictionary *model = arguments[@"model"];
  if (![model isKindOfClass:NSDictionary.class]) {
    ISEFail(error, @"modelContractMismatch", @"Missing model configuration.");
    return nil;
  }
  id policy = arguments[@"providerFailurePolicy"];
  if (![policy isEqual:@"failClosed"] && ![policy isEqual:@"allowCpuOnly"]) {
    ISEFail(error, @"modelContractMismatch", @"Invalid providerFailurePolicy.");
    return nil;
  }

  ISEModelRequest *request = [[ISEModelRequest alloc] init];
  request.allowCpuOnly = [policy isEqual:@"allowCpuOnly"];
  NSArray<NSString *> *requiredKeys = @[
    @"modelAssetPath", @"converterMetadataAssetPath", @"contractAssetPath", @"expectedModelId",
    @"expectedModelVersion", @"expectedSha256", @"expectedOnnxRuntimeVersion"
  ];
  for (NSString *key in requiredKeys) {
    if (!ISENonBlankString(model[key])) {
      ISEFail(error, @"modelContractMismatch",
              [NSString stringWithFormat:@"Missing or invalid field: %@", key]);
      return nil;
    }
  }
  request.expectedModelId = model[@"expectedModelId"];
  request.expectedModelVersion = model[@"expectedModelVersion"];
  request.expectedOnnxRuntimeVersion = model[@"expectedOnnxRuntimeVersion"];
  request.expectedSha256 = [(NSString *)model[@"expectedSha256"] lowercaseString];
  NSCharacterSet *nonHex =
      [[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"] invertedSet];
  if (request.expectedSha256.length != 64 ||
      [request.expectedSha256 rangeOfCharacterFromSet:nonHex].location != NSNotFound) {
    ISEFail(error, @"modelIntegrityFailed",
            @"Expected model SHA-256 must be exactly 64 hexadecimal characters.");
    return nil;
  }

  NSMutableDictionary<NSString *, NSNumber *> *versions = [NSMutableDictionary dictionary];
  for (NSArray<NSString *> *field in ISEContractVersionFields()) {
    NSInteger expected = 0;
    if (!ISEReadInteger(model[field[1]], &expected) || expected <= 0) {
      ISEFail(error, @"modelContractMismatch",
              [NSString stringWithFormat:@"Missing or invalid positive integer: %@", field[1]]);
      return nil;
    }
    versions[field[0]] = @(expected);
  }
  request.expectedContractVersions = versions;

  NSString *modelPath = [self pathForFlutterAsset:model[@"modelAssetPath"]];
  if (!modelPath) {
    ISEFail(error, @"modelMissing", @"Bundled model asset was not found.");
    return nil;
  }
  NSString *metadataPath = [self pathForFlutterAsset:model[@"converterMetadataAssetPath"]];
  if (!metadataPath) {
    ISEFail(error, @"modelMetadataMissing", @"Converter metadata asset was not found.");
    return nil;
  }
  NSString *contractPath = [self pathForFlutterAsset:model[@"contractAssetPath"]];
  if (!contractPath) {
    ISEFail(error, @"modelContractMismatch", @"Model contract asset was not found.");
    return nil;
  }
  request.modelPath = modelPath;
  request.metadataPath = metadataPath;
  request.contractPath = contractPath;
  return request;
}

- (nullable NSString *)pathForFlutterAsset:(NSString *)assetPath {
  NSString *key = [self.registrar lookupKeyForAsset:assetPath];
  if (!key) return nil;
  return [NSBundle.mainBundle pathForResource:key ofType:nil];
}

#pragma mark AR session

- (BOOL)startRuntime:(NSError **)error {
  if (!self.initialized) {
    return ISEFail(error, @"modelInitializationFailed",
                   @"Engine must be initialized before start().");
  }
  self.resumeAfterBackground = NO;
  [self startSession];
  return YES;
}

- (void)stopRuntime {
  self.resumeAfterBackground = NO;
  [self stopSession];
}

- (void)startSession {
  if (self.running) return;
  ARWorldTrackingConfiguration *configuration = [[ARWorldTrackingConfiguration alloc] init];
  configuration.planeDetection = ARPlaneDetectionNone;
  self.arSessionEpoch += 1;
  ARSession *session = [[ARSession alloc] init];
  // The default delegate queue is the main queue, which keeps every callback on the thread that
  // owns this plugin's state.
  session.delegate = self;
  self.arSession = session;
  self.running = YES;
  [session runWithConfiguration:configuration
                        options:ARSessionRunOptionResetTracking |
                                ARSessionRunOptionRemoveExistingAnchors];
  [self emitDiagnostics];
}

- (void)stopSession {
  if (!self.running) return;
  ARSession *session = self.arSession;
  self.arSession = nil;
  self.running = NO;
  session.delegate = nil;
  [session pause];
  [self emitDiagnostics];
}

- (void)teardownRuntime {
  [self stopRuntime];
  self.modelVersion = nil;
  self.modelSha256 = nil;
  self.providerStatus = nil;
  self.initialized = NO;
}

- (void)session:(ARSession *)session didUpdateFrame:(ARFrame *)frame {
  if (session != self.arSession) return;
  ARCamera *camera = frame.camera;
  matrix_float4x4 transform = camera.transform;
  simd_quatf quaternion = simd_quaternion(transform);
  int64_t timestampUs = (int64_t)llround(frame.timestamp * 1000000.0);
  NSString *tracking = @"stopped";
  if (camera.trackingState == ARTrackingStateNormal) {
    tracking = @"tracking";
  } else if (camera.trackingState == ARTrackingStateLimited) {
    tracking = camera.trackingStateReason == ARTrackingStateReasonRelocalizing ? @"relocalizing"
                                                                             : @"limited";
  }

  NSDictionary *pose = @{
    @"position" : @[ @(transform.columns[3].x), @(transform.columns[3].y), @(transform.columns[3].z) ],
    @"orientation" : @[
      @(quaternion.vector.x), @(quaternion.vector.y), @(quaternion.vector.z), @(quaternion.vector.w)
    ],
    @"timestampUs" : @(timestampUs),
    @"sessionEpoch" : @(self.arSessionEpoch),
    @"frameId" : [NSString stringWithFormat:@"ar:%ld", (long)self.arSessionEpoch],
  };
  [self emit:@{@"type" : @"arSample", @"pose" : pose, @"trackingState" : tracking}];
}

- (void)sessionWasInterrupted:(ARSession *)session {
  if (session != self.arSession) return;
  [self emitLoss:@"arTrackingLost" message:@"ARKit session interrupted."];
}

- (void)sessionInterruptionEnded:(ARSession *)session {
  if (session != self.arSession) return;
  self.arSessionEpoch += 1;
  [self emitLoss:@"sessionRestarted"
         message:@"ARKit interruption ended; fresh localization evidence is required."];
}

- (void)session:(ARSession *)session didFailWithError:(NSError *)error {
  if (session != self.arSession) return;
  [self emitLoss:@"arTrackingLost" message:error.localizedDescription ?: @"ARKit session failed."];
}

#pragma mark Scene lifecycle

- (void)sceneDidEnterBackground:(UIScene *)scene {
  if (!self.running) return;
  [self stopSession];
  self.resumeAfterBackground = YES;
  [self emitLoss:@"arTrackingLost" message:@"ARKit paused while the app is in the background."];
}

- (void)sceneWillEnterForeground:(UIScene *)scene {
  if (!self.resumeAfterBackground) return;
  self.resumeAfterBackground = NO;
  // Restarts with a new AR session epoch, so fresh evidence is required.
  [self startSession];
}

#pragma mark Events

- (FlutterError *_Nullable)onListenWithArguments:(id _Nullable)arguments
                                       eventSink:(FlutterEventSink)events {
  self.eventSink = events;
  return nil;
}

- (FlutterError *_Nullable)onCancelWithArguments:(id _Nullable)arguments {
  self.eventSink = nil;
  return nil;
}

- (void)emit:(NSDictionary *)event {
  NSAssert(NSThread.isMainThread, @"Events must be emitted on the main thread.");
  FlutterEventSink sink = self.eventSink;
  if (sink) sink(event);
}

- (void)emitLoss:(NSString *)reason message:(NSString *)message {
  [self emit:@{@"type" : @"loss", @"reason" : reason, @"message" : message}];
}

- (void)emitDiagnostics {
  if (!self.initialized) return;
  [self emit:@{
    @"type" : @"diagnostics",
    @"platform" : @"ios",
    @"arCapability" : @"ARKit",
    @"modelVersion" : self.modelVersion ?: @"",
    @"modelSha256" : self.modelSha256 ?: @"",
    @"onnxRuntimeVersion" : ORTVersion() ?: @"",
    @"preferredExecutionProvider" : @"CoreML",
    @"providerInitialization" : self.providerStatus ?: @"",
    @"arSessionEpoch" : @(self.arSessionEpoch),
  }];
}

@end
