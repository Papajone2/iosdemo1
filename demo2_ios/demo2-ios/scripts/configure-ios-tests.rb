require 'xcodeproj'

root = File.expand_path('..', __dir__)
ios = File.join(root, 'artifacts/monero2014/ios')
project_path = File.join(ios, 'MoneroWallet.xcodeproj')
project = Xcodeproj::Project.open(project_path)
app = project.targets.find { |target| target.name == 'MoneroWallet' }
abort 'Missing generated MoneroWallet target' unless app

tests = project.targets.find { |target| target.name == 'MoneroWalletTests' }
unless tests
  tests = project.new_target(:unit_test_bundle, 'MoneroWalletTests', :ios, '16.4')
  tests.add_dependency(app)
  group = project.main_group.new_group('MoneroWalletTests')
  file = group.new_file('../modules/monero-engine/ios/Tests/WalletEngineTests.swift')
  tests.source_build_phase.add_file_reference(file)
  tests.build_configurations.each do |config|
    config.build_settings['PRODUCT_NAME'] = 'MoneroWalletTests'
    config.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] = 'com.monero2014.wallet.tests'
    config.build_settings['GENERATE_INFOPLIST_FILE'] = 'YES'
    config.build_settings['SWIFT_VERSION'] = '5.0'
    config.build_settings['TEST_HOST'] = '$(BUILT_PRODUCTS_DIR)/MoneroWallet.app/MoneroWallet'
    config.build_settings['BUNDLE_LOADER'] = '$(TEST_HOST)'
    config.build_settings['TARGETED_DEVICE_FAMILY'] = '1'
  end
  project.save
end

tests.build_configurations.each { |config| config.build_settings['PRODUCT_NAME'] = 'MoneroWalletTests' }

ui_tests = project.targets.find { |target| target.name == 'MoneroWalletUITests' }
unless ui_tests
  ui_tests = project.new_target(:ui_test_bundle, 'MoneroWalletUITests', :ios, '16.4')
  ui_tests.add_dependency(app)
  group = project.main_group.new_group('MoneroWalletUITests')
  file = group.new_file('../modules/monero-engine/ios/UITests/OnboardingTests.swift')
  ui_tests.source_build_phase.add_file_reference(file)
  ui_tests.build_configurations.each do |config|
    config.build_settings['PRODUCT_NAME'] = 'MoneroWalletUITests'
    config.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] = 'com.monero2014.wallet.uitests'
    config.build_settings['GENERATE_INFOPLIST_FILE'] = 'YES'
    config.build_settings['SWIFT_VERSION'] = '5.0'
    config.build_settings['TEST_TARGET_NAME'] = 'MoneroWallet'
    config.build_settings['TARGETED_DEVICE_FAMILY'] = '1'
  end
end

# Simulator-only ad-hoc entitlements; physical builds still need a real Apple team.
simulator_entitlements = File.join(ios, 'MoneroWallet/Simulator.entitlements')
Xcodeproj::Plist.write_to_path({
  'application-identifier' => 'SIMULATOR0.$(PRODUCT_BUNDLE_IDENTIFIER)',
  'com.apple.developer.team-identifier' => 'SIMULATOR0',
  'keychain-access-groups' => ['SIMULATOR0.$(PRODUCT_BUNDLE_IDENTIFIER)'],
  'get-task-allow' => true
}, simulator_entitlements)
app.build_configurations.each do |config|
  config.build_settings['CODE_SIGN_ENTITLEMENTS[sdk=iphonesimulator*]'] = 'MoneroWallet/Simulator.entitlements'
end
project.save

scheme_path = File.join(project_path, 'xcshareddata/xcschemes/MoneroWallet.xcscheme')
scheme = Xcodeproj::XCScheme.new(scheme_path)
if scheme.test_action.testables.empty?
  scheme.add_test_target(tests)
  scheme.add_test_target(ui_tests)
elsif scheme.test_action.testables.length == 1
  scheme.add_test_target(ui_tests)
end
scheme.save!

podfile = File.join(ios, 'Podfile')
text = File.read(podfile)
unless text.include?("target 'MoneroWalletTests'")
  marker = '  post_install do |installer|'
  abort 'Missing generated CocoaPods post-install marker' unless text.include?(marker)
  text.sub!(marker, "  target 'MoneroWalletTests' do\n    inherit! :search_paths\n  end\n\n#{marker}")
  File.write(podfile, text)
end
