Pod::Spec.new do |s|
  s.name             = 'indoor_spatial_engine'
  s.version          = '1.0.0'
  s.summary          = 'Fail-closed indoor localization runtime for Flutter.'
  s.description      = <<-DESC
Indoor localization plugin using ARKit, ONNX Runtime CoreML EP, and deterministic Dart fusion.
                       DESC
  s.homepage         = 'https://github.com/devsoluxhq/flutter-indoor-spatial-engine'
  s.license          = { :type => 'MIT', :file => '../LICENSE' }
  s.author           = 'DevSolux'
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*.{h,m}'
  s.dependency 'Flutter'
  s.dependency 'onnxruntime-objc', '1.30.0'
  s.platform         = :ios, '26.0'
  s.static_framework = true
  s.frameworks       = 'ARKit', 'AVFoundation', 'Foundation', 'UIKit'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.resource_bundles = { 'indoor_spatial_engine_privacy' => ['Resources/PrivacyInfo.xcprivacy'] }
end
