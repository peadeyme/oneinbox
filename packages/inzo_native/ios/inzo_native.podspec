Pod::Spec.new do |s|
  s.name             = 'inzo_native'
  s.version          = '0.0.1'
  s.summary          = 'Inzo native helpers'
  s.description      = 'Text recognition with Apple Vision and the system video player with picture-in-picture.'
  s.homepage         = 'https://inzo.chat'
  s.license          = { :type => 'MIT' }
  s.author           = { 'Inzo' => 'dev@inzo.app' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform         = :ios, '13.0'
  s.frameworks       = 'Vision', 'AVKit', 'AVFoundation'
  # voice typing (native/tinyasr), made by tool/build_tinyasr.sh before the build
  s.vendored_frameworks = 'Frameworks/tinyasr.framework' if File.exist?(File.join(__dir__, 'Frameworks/tinyasr.framework'))
  s.swift_version    = '5.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
