Pod::Spec.new do |s|
  s.name         = 'DecenterAds'
  s.version      = '1.0.1'
  s.summary      = 'decenterads ad SDK for iOS: banner, interstitial, video, rewarded, ad pods, audio, native.'
  s.homepage     = 'https://github.com/decenterads/decenterads-sdk-ios'
  s.license      = { :type => 'MIT', :file => 'LICENSE' }
  s.author       = { 'decenterads' => 'support@decenterads.com' }
  s.source       = { :git => 'https://github.com/decenterads/decenterads-sdk-ios.git', :tag => "v#{s.version}" }
  s.platform     = :ios, '14.0'
  s.swift_version = '5.9'
  s.default_subspecs = 'Core'

  s.subspec 'Core' do |core|
    core.source_files = 'Sources/DecenterAds/**/*.swift'
    core.resource_bundles = { 'DecenterAds' => ['Sources/DecenterAds/Resources/PrivacyInfo.xcprivacy'] }
    core.frameworks = 'UIKit', 'WebKit', 'AVFoundation', 'AdSupport', 'AppTrackingTransparency', 'Network', 'StoreKit'
  end

  # optional consent form: pod 'DecenterAds/Consent'
  s.subspec 'Consent' do |consent|
    consent.source_files = 'Sources/DecenterAdsConsent/**/*.swift'
    consent.dependency 'DecenterAds/Core'
    consent.dependency 'GoogleUserMessagingPlatform', '~> 3.1'
  end
end
