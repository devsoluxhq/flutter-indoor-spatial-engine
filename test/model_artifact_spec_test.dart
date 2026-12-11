import 'package:flutter_test/flutter_test.dart';
import 'package:indoor_spatial_engine/indoor_spatial_engine.dart';

void main() {
  test('runtime version is pinned by default', () {
    const spec = ModelArtifactSpec(
      modelAssetPath: 'model.ort',
      converterMetadataAssetPath: 'model.ort.metadata.json',
      contractAssetPath: 'model.contract.json',
      expectedModelId: 'fixture',
      expectedModelVersion: '1.0',
      expectedSha256:
          'ABCDEF0000000000000000000000000000000000000000000000000000000000',
    );

    expect(spec.expectedOnnxRuntimeVersion, '1.30.0');
    expect(
      spec.toMap()['expectedSha256'],
      'abcdef0000000000000000000000000000000000000000000000000000000000',
    );
  });
}
