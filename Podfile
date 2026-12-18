platform :ios, '14.0'

project 'ReadiumOCExample.xcodeproj'
workspace 'ReadiumOCExample.xcworkspace'

target 'ReadiumOCExample' do
  # Static library integration (no use_frameworks!), resolved from the local podspec.
  # pod 'ReadiumOC', :path => '..'
  pod 'EpubSources', :path => '.'
end

post_install do |installer|
  installer.pods_project.targets.each do |target|
    target.build_configurations.each do |config|
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '13.0' if config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'].to_f < 13.0
      # Resource bundles do not need signing.
      config.build_settings['CODE_SIGNING_ALLOWED'] = 'NO' if target.respond_to?(:product_type) && target.product_type == 'com.apple.product-type.bundle'
    end
  end
end
