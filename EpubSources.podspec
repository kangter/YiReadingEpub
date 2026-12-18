Pod::Spec.new do |s|
  s.name             = 'EpubSources'
  s.version          = '0.1.0'
  s.summary          = 'Objective-C toolkit to parse and render EPUB, PDF and comic book publications.'
  s.description      = <<-DESC
    EpubSources is an Objective-C port of the core features of the Readium Swift toolkit:
    * Shared: publication models (manifest, metadata, links, locators), resources, fetchers, ZIP archives and services.
    * Streamer: parsers for EPUB 2/3 (including IDPF/Adobe font deobfuscation), PDF, CBZ and Readium Web Publications.
    * Navigator: EPUB navigator (WKWebView, paginated/scrolled, fixed layout, preferences, highlights, selection),
      PDF navigator (PDFKit) and image navigator (CBZ).
  DESC
  s.homepage         = 'https://github.com/readium/swift-toolkit'
  s.license          = { :type => 'BSD-3-Clause', :file => 'LICENSE' }
  s.author           = { 'EpubSources' => 'epubsources@example.com' }
  s.source           = { :git => 'https://example.com/EpubSources.git', :tag => s.version.to_s }

  s.ios.deployment_target = '13.0'
  s.requires_arc     = true
  s.default_subspecs = 'Shared', 'Streamer', 'Navigator'

  s.subspec 'Shared' do |ss|
    ss.source_files = 'Sources/Shared/**/*.{h,m}'
    ss.public_header_files = 'Sources/Shared/**/*.h'
    ss.frameworks = 'Foundation'
    ss.libraries = 'z'
  end

  s.subspec 'Streamer' do |ss|
    ss.dependency 'EpubSources/Shared'
    ss.source_files = 'Sources/Streamer/**/*.{h,m}'
    ss.public_header_files = 'Sources/Streamer/**/*.h'
    ss.frameworks = 'Foundation', 'CoreGraphics', 'ImageIO', 'PDFKit'
  end

  s.subspec 'Navigator' do |ss|
    ss.dependency 'EpubSources/Shared'
    ss.source_files = 'Sources/Navigator/**/*.{h,m}'
    ss.public_header_files = 'Sources/Navigator/**/*.h'
    ss.resource_bundles = { 'EpubSourcesNavigator' => ['Sources/Navigator/Resources/*.{js,css}'] }
    ss.frameworks = 'UIKit', 'WebKit', 'PDFKit'
  end
end
