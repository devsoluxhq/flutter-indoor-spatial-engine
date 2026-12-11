Pod::Spec.new do |s|
  s.name             = 'indoor_spatial_engine'
  s.version          = '1.0.0'
  s.summary          = 'Fail-closed indoor localization runtime for Flutter.'
  s.description      = <<-DESC
Indoor localization plugin using ARKit, ONNX Runtime CoreML EP, and deterministic Dart fusion.
                       DESC
  s.homepage         = 'https://devsolux.com'
  s.license          = { :type => 'Other', :file => '../LICENSE' }
  s.author           = 'DevSolux'
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*.{h,m,mm}'
  s.dependency 'Flutter'
  s.dependency 'onnxruntime-objc', '1.30.0'
  s.platform = :ios, '26.0'
  s.ios.deployment_target = '26.0'
  s.static_framework = true
  s.frameworks = 'ARKit', 'AVFoundation', 'Foundation', 'UIKit'
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++17'
  }
end
