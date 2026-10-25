Pod::Spec.new do |s|
  s.name             = 'tdlib_ios'
  s.version          = '0.0.1'
  s.summary          = 'TDLib for Inzo'
  s.description      = 'Links the prebuilt TDLib static framework so Dart FFI can call td_json functions.'
  s.homepage         = 'https://github.com/Swiftgram/TDLibFramework'
  s.license          = { :type => 'MIT' }
  s.author           = { 'Inzo' => 'dev@inzo.app' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform         = :ios, '13.0'
  s.vendored_frameworks = 'Frameworks/TDLibFramework.framework'
  s.libraries        = 'c++', 'z'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
