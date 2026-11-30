Pod::Spec.new do |s|
  s.name = 'MoneroEngine'
  s.version = '1.0.0'
  s.summary = 'On-device Monero wallet bridge for Expo'
  s.description = 'Serial native Monero operations with device-only Keychain passwords.'
  s.license = { :type => 'MIT' }
  s.author = 'monero2014 contributors'
  s.homepage = 'https://github.com/Papajone2/demo2'
  s.source = { :git => 'https://github.com/Papajone2/demo2.git' }
  s.platform = :ios, '16.4'
  s.swift_version = '5.0'
  s.static_framework = true
  s.dependency 'ExpoModulesCore'
  s.source_files = '*.swift'
  s.vendored_frameworks = 'Frameworks/MoneroWalletC.xcframework'
  s.resource_bundles = { 'MoneroEngineResources' => ['Frameworks/Resources/*'] }
  s.frameworks = 'Security', 'CryptoKit', 'UIKit'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
