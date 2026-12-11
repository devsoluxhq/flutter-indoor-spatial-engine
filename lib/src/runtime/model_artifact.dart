/// Identity of the approved model artifact, validated natively before any
/// ONNX Runtime session is created.
///
/// The three paths are Flutter asset keys declared by the application. The
/// native runtime checks the model's SHA-256, the converter metadata, the
/// semantic contract, and the linked ONNX Runtime version, and fails closed on
/// any mismatch.
final class ModelArtifactSpec {
  /// Creates a model artifact specification.
  const ModelArtifactSpec({
    required this.modelAssetPath,
    required this.converterMetadataAssetPath,
    required this.contractAssetPath,
    required this.expectedModelId,
    required this.expectedModelVersion,
    required this.expectedSha256,
    this.expectedOnnxRuntimeVersion = '1.30.0',
    this.inputContractVersion = 1,
    this.outputContractVersion = 1,
    this.stateContractVersion = 1,
    this.preprocessingContractVersion = 1,
  }) : assert(modelAssetPath != ''),
       assert(converterMetadataAssetPath != ''),
       assert(contractAssetPath != ''),
       assert(expectedModelId != ''),
       assert(expectedModelVersion != ''),
       assert(expectedSha256.length == 64),
       assert(expectedOnnxRuntimeVersion != ''),
       assert(inputContractVersion > 0),
       assert(outputContractVersion > 0),
       assert(stateContractVersion > 0),
       assert(preprocessingContractVersion > 0);

  /// Asset key of the ONNX Runtime `.ort` model.
  final String modelAssetPath;

  /// Asset key of the converter-generated `<model>.ort.metadata.json`.
  final String converterMetadataAssetPath;

  /// Asset key of the reviewed semantic model contract JSON.
  final String contractAssetPath;

  /// Model identifier that the contract must declare (case-sensitive).
  final String expectedModelId;

  /// Model version that the contract must declare (case-sensitive).
  final String expectedModelVersion;

  /// Expected SHA-256 of the model bytes, as 64 hexadecimal characters.
  final String expectedSha256;

  /// ONNX Runtime version the model was converted for and that the linked
  /// runtime must report. Defaults to the pinned `1.30.0`.
  final String expectedOnnxRuntimeVersion;

  /// Required input contract version.
  final int inputContractVersion;

  /// Required output contract version.
  final int outputContractVersion;

  /// Required state contract version.
  final int stateContractVersion;

  /// Required preprocessing contract version.
  final int preprocessingContractVersion;

  /// Serializes this specification for the platform channel.
  Map<String, Object> toMap() => <String, Object>{
    'modelAssetPath': modelAssetPath,
    'converterMetadataAssetPath': converterMetadataAssetPath,
    'contractAssetPath': contractAssetPath,
    'expectedModelId': expectedModelId,
    'expectedModelVersion': expectedModelVersion,
    'expectedSha256': expectedSha256.toLowerCase(),
    'expectedOnnxRuntimeVersion': expectedOnnxRuntimeVersion,
    'inputContractVersion': inputContractVersion,
    'outputContractVersion': outputContractVersion,
    'stateContractVersion': stateContractVersion,
    'preprocessingContractVersion': preprocessingContractVersion,
  };
}
