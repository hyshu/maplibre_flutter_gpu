require 'tmpdir'

# Flutter installs a local pod, so CocoaPods skips prepare_command. Extract
# beside the archive and expose the complete framework in one rename.
bridge = 'maplibre_flutter_gpu/Frameworks/MapLibreBridge.xcframework'
framework = File.expand_path(bridge, __dir__)
archive = "#{framework}.zip"
if File.file?(archive) && !File.directory?(framework)
  Dir.mktmpdir('bridge-', File.dirname(framework)) do |temp|
    raise 'Cannot extract MapLibreBridge' unless system('/usr/bin/ditto', '-x', '-k', archive, temp)
    begin
      File.rename(File.join(temp, File.basename(framework)), framework)
    rescue Errno::ENOTEMPTY, Errno::EEXIST
      # Another pod install finished first.
      raise unless File.file?(File.join(framework, 'Info.plist'))
    end
  end
end

Pod::Spec.new do |s|
  s.name = 'maplibre_flutter_gpu'
  s.version = '0.5.0-dev.2'
  s.summary = 'MapLibre maps rendered with Flutter GPU.'
  s.description = <<-DESC
MapLibre maps for Flutter, rendered with Flutter GPU.
                       DESC
  s.homepage = 'https://github.com/hyshu/maplibre_flutter_gpu'
  s.license = { :file => '../LICENSE' }
  s.author = {
    'MapLibre Flutter GPU contributors' =>
      'https://github.com/hyshu/maplibre_flutter_gpu'
  }
  s.source = { :path => '.' }

  s.source_files = 'maplibre_flutter_gpu/Sources/maplibre_flutter_gpu/**/*'
  # MapLibreBridge.xcframework holds dynamic frameworks. Each one links its own
  # system dependencies, so the host app needs no extra linker settings.
  s.vendored_frameworks = bridge
  s.preserve_paths = bridge

  s.ios.deployment_target = '15.5'
  s.osx.deployment_target = '14.3'
  s.ios.dependency 'Flutter'
  s.osx.dependency 'FlutterMacOS'

  s.ios.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386'
  }
  s.osx.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version = '5.9'
end
