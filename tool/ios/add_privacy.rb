# 23-12: the privacy manifests Apple asks for (which system data the app reads and why, what is
# collected): one in the app, one in the widgets. Runs after add_widgets.rb.
require "xcodeproj"
require "fileutils"

p = Xcodeproj::Project.open("ios/Runner.xcodeproj")
{ "Runner" => "ios/Runner", "InzoWidgets" => "ios/InzoWidgets" }.each do |name, dir|
  t = p.targets.find { |x| x.name == name }
  abort "no #{name} target" unless t
  FileUtils.mkdir_p(dir)
  FileUtils.cp("tool/ios/privacy/#{name}.xcprivacy", "#{dir}/PrivacyInfo.xcprivacy")
  g = p.main_group[name]
  next if t.resources_build_phase.files_references.any? { |f| f && f.path == "PrivacyInfo.xcprivacy" }
  t.resources_build_phase.add_file_reference(g.new_reference("PrivacyInfo.xcprivacy"), true)
end
p.save
puts "privacy manifests added"
