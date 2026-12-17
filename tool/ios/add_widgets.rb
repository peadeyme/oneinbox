# K2 (17-12): adds Inzo's widget extension (tool/ios/widgets) to the Xcode project that
# `flutter create` made, embeds it in Runner, and gives both the shared app group.
require "xcodeproj"
require "fileutils"

proj_path = "ios/Runner.xcodeproj"
p = Xcodeproj::Project.open(proj_path)
runner = p.targets.find { |t| t.name == "Runner" }
abort "no Runner target" unless runner
if p.targets.any? { |t| t.name == "InzoWidgets" }
  puts "widgets already there"
  exit 0
end

FileUtils.mkdir_p("ios/InzoWidgets")
%w[InzoWidgets.swift Info.plist InzoWidgets.entitlements].each { |f| FileUtils.cp("tool/ios/widgets/#{f}", "ios/InzoWidgets/#{f}") }
FileUtils.cp("tool/ios/widgets/Runner.entitlements", "ios/Runner/Runner.entitlements")

# the same version as the app (Xcode warns, and the App Store refuses, when they differ)
v = File.read("pubspec.yaml")[/^version:\s*([0-9.]+)\+(\d+)/]
ver_name, ver_num = $1 || "1.0.0", $2 || "1"

ext = p.new_target(:app_extension, "InzoWidgets", :ios, "16.0")
group = p.main_group.new_group("InzoWidgets", "InzoWidgets")
src = group.new_reference("InzoWidgets.swift")
group.new_reference("Info.plist")
group.new_reference("InzoWidgets.entitlements")
ext.add_file_references([src])
%w[WidgetKit SwiftUI AppIntents].each do |fw|
  ref = p.frameworks_group.new_file("System/Library/Frameworks/#{fw}.framework", :sdk_root)
  ext.frameworks_build_phase.add_file_reference(ref, true)
end

ext.build_configurations.each do |c|
  s = c.build_settings
  s["PRODUCT_BUNDLE_IDENTIFIER"] = "com.peadey.inzo.InzoWidgets"
  s["PRODUCT_NAME"] = "$(TARGET_NAME)"
  s["INFOPLIST_FILE"] = "InzoWidgets/Info.plist"
  s["CODE_SIGN_ENTITLEMENTS"] = "InzoWidgets/InzoWidgets.entitlements"
  s["SWIFT_VERSION"] = "5.0"
  s["IPHONEOS_DEPLOYMENT_TARGET"] = "16.0"
  s["TARGETED_DEVICE_FAMILY"] = "1,2"
  s["SKIP_INSTALL"] = "YES"
  s["GENERATE_INFOPLIST_FILE"] = "NO"
  s["MARKETING_VERSION"] = ver_name
  s["CURRENT_PROJECT_VERSION"] = ver_num
  s["LD_RUNPATH_SEARCH_PATHS"] = "$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks"
  s["ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME"] = ""
  s["ASSETCATALOG_COMPILER_WIDGET_BACKGROUND_COLOR_NAME"] = ""
end
runner.build_configurations.each { |rc| rc.build_settings["CODE_SIGN_ENTITLEMENTS"] = "Runner/Runner.entitlements" }
p.main_group["Runner"].new_reference("Runner.entitlements")

# Runner builds the extension and embeds it; the embed phase goes before Flutter's scripts
# (otherwise Xcode reports a build cycle)
runner.add_dependency(ext)
embed = runner.new_copy_files_build_phase("Embed Foundation Extensions")
embed.dst_subfolder_spec = "13"
bf = embed.add_file_reference(ext.product_reference, true)
bf.settings = { "ATTRIBUTES" => ["RemoveHeadersOnCopy"] }
phases = runner.build_phases
phases.delete(embed)
idx = phases.index { |ph| ph.is_a?(Xcodeproj::Project::Object::PBXShellScriptBuildPhase) && ph.name.to_s =~ /Thin Binary|Run Script/ }
phases.insert(idx || phases.length, embed)
p.save
puts "widgets added"
