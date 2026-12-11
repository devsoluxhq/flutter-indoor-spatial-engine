final class ModelArtifactSpec {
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
  })  : assert(modelAssetPath != ''),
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

  final String modelAssetPath;
  final String converterMetadataAssetPath;
  final String contractAssetPath;
  final String expectedModelId;
  final String expectedModelVersion;
  final String expectedSha256;
  final String expectedOnnxRuntimeVersion;
  final int inputContractVersion;
  final int outputContractVersion;
  final int stateContractVersion;
  final int preprocessingContractVersion;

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
