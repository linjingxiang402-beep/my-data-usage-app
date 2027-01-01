# 重新生成 MyDataUsage.xcodeproj。增加或删除 Swift 文件以后运行：
#   gem install xcodeproj -v 1.29.1 && ruby tools/make_project.rb
require 'fileutils'
require 'xcodeproj'

ROOT = File.expand_path('..', __dir__)
PATH = File.join(ROOT, 'MyDataUsage.xcodeproj')
IOS = '26.0'

FileUtils.rm_rf(PATH)
project = Xcodeproj::Project.new(PATH, false, 77)
project.root_object.development_region = 'zh-Hans'
project.root_object.preferred_project_object_version = '77'
project.root_object.known_regions = %w[zh-Hans Base]
project.root_object.attributes['LastUpgradeCheck'] = '2600'
project.root_object.attributes['LastSwiftUpdateCheck'] = '2600'

config = project.new_file('Config/App.xcconfig')

# 每个文件夹对应一个分组，里面的代码文件按名字排序。
sources = %w[Core Shared App Widget Tests/AppTests Tests/ScreenTests].to_h do |folder|
  group = project.new_group(File.basename(folder), folder)
  files = Dir.children(File.join(ROOT, folder)).grep(/\.(swift|metal)\z/).sort.map { |name| group.new_file(name) }
  [folder, files]
end
assets = project['App'].new_file('Assets.xcassets')
pictures = project['Shared'].new_file('Pictures.xcassets')
project['App'].new_file('Info.plist')
project['App'].new_file('App.entitlements')
project['Widget'].new_file('Info.plist')
project['Widget'].new_file('Widget.entitlements')

app = project.new_target(:application, 'MyDataUsage', :ios, IOS, nil, :swift)
widget = project.new_target(:app_extension, 'DataUsageWidget', :ios, IOS, nil, :swift)
tests = project.new_target(:unit_test_bundle, 'AppTests', :ios, IOS, nil, :swift)
# 只用来给灵动岛截图，不放进平时的测试里。
screens = project.new_target(:ui_test_bundle, 'ScreenTests', :ios, IOS, nil, :swift)

app.add_file_references(sources['Core'] + sources['Shared'] + sources['App'])
app.add_resources([assets, pictures])
widget.add_file_references(sources['Core'] + sources['Shared'] + sources['Widget'])
widget.add_resources([pictures])
tests.add_file_references(sources['Tests/AppTests'])
screens.add_file_references(sources['Tests/ScreenTests'])

app.add_dependency(widget)
embed = app.new_copy_files_build_phase('Embed Foundation Extensions')
embed.symbol_dst_subfolder_spec = :plug_ins
embed.add_file_reference(widget.product_reference).settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
tests.add_dependency(app)
screens.add_dependency(app)

project.build_configurations.each do |c|
  c.base_configuration_reference = config
  c.build_settings.merge!(
    'IPHONEOS_DEPLOYMENT_TARGET' => IOS,
    'SDKROOT' => 'iphoneos',
    'SWIFT_VERSION' => '5.0',
    'TARGETED_DEVICE_FAMILY' => '1',
    'CODE_SIGN_STYLE' => 'Automatic',
    'ENABLE_USER_SCRIPT_SANDBOXING' => 'YES',
    'GENERATE_INFOPLIST_FILE' => 'NO',
    'SWIFT_EMIT_LOC_STRINGS' => 'NO'
  )
end

def configure(target, settings)
  target.build_configurations.each do |c|
    # 只留自己写的设置，其他都用 Xcode 默认值和上面的公共设置。
    keep = c.build_settings.slice('SWIFT_ACTIVE_COMPILATION_CONDITIONS', 'SWIFT_OPTIMIZATION_LEVEL')
    c.build_settings.replace(keep.merge(settings))
  end
end

configure(app,
          'PRODUCT_NAME' => '$(TARGET_NAME)',
          'PRODUCT_BUNDLE_IDENTIFIER' => '$(APP_ID)',
          'INFOPLIST_FILE' => 'App/Info.plist',
          'CODE_SIGN_ENTITLEMENTS' => 'App/App.entitlements',
          'ASSETCATALOG_COMPILER_APPICON_NAME' => 'AppIcon',
          'LD_RUNPATH_SEARCH_PATHS' => ['$(inherited)', '@executable_path/Frameworks'])
configure(widget,
          'PRODUCT_NAME' => '$(TARGET_NAME)',
          'PRODUCT_BUNDLE_IDENTIFIER' => '$(APP_ID).widget',
          'INFOPLIST_FILE' => 'Widget/Info.plist',
          'CODE_SIGN_ENTITLEMENTS' => 'Widget/Widget.entitlements',
          'APPLICATION_EXTENSION_API_ONLY' => 'YES',
          'SKIP_INSTALL' => 'YES',
          'LD_RUNPATH_SEARCH_PATHS' => ['$(inherited)', '@executable_path/Frameworks',
                                        '@executable_path/../../Frameworks'])
configure(tests,
          'PRODUCT_NAME' => '$(TARGET_NAME)',
          'PRODUCT_BUNDLE_IDENTIFIER' => '$(APP_ID).tests',
          'GENERATE_INFOPLIST_FILE' => 'YES',
          'BUNDLE_LOADER' => '$(TEST_HOST)',
          'TEST_HOST' => '$(BUILT_PRODUCTS_DIR)/MyDataUsage.app/MyDataUsage')
configure(screens,
          'PRODUCT_NAME' => '$(TARGET_NAME)',
          'PRODUCT_BUNDLE_IDENTIFIER' => '$(APP_ID).screens',
          'GENERATE_INFOPLIST_FILE' => 'YES',
          'TEST_TARGET_NAME' => 'MyDataUsage')

# Debug 才有 DEBUG 标记，模拟数据只在 Debug 里存在。
[app, widget, tests, screens].each do |target|
  target.build_configurations.each do |c|
    if c.name == 'Debug'
      c.build_settings['SWIFT_ACTIVE_COMPILATION_CONDITIONS'] = 'DEBUG'
      c.build_settings['SWIFT_OPTIMIZATION_LEVEL'] = '-Onone'
      c.build_settings['ENABLE_TESTABILITY'] = 'YES'
    else
      c.build_settings.delete('SWIFT_ACTIVE_COMPILATION_CONDITIONS')
      c.build_settings['SWIFT_OPTIMIZATION_LEVEL'] = '-O'
      c.build_settings['VALIDATE_PRODUCT'] = 'YES' unless [tests, screens].include?(target)
    end
  end
end

# 系统框架由 Swift 自动链接，不需要写死的 SDK 路径。
[app, widget, tests, screens].each { |target| target.frameworks_build_phase.clear }
project.frameworks_group.recursive_children.each(&:remove_from_project)
project.frameworks_group.remove_from_project

project.root_object.attributes['TargetAttributes'] = {
  tests.uuid => { 'TestTargetID' => app.uuid },
  screens.uuid => { 'TestTargetID' => app.uuid }
}
project.save

scheme = Xcodeproj::XCScheme.new
scheme.configure_with_targets(app, tests)
scheme.save_as(PATH, 'MyDataUsage', true)

scheme = Xcodeproj::XCScheme.new
scheme.configure_with_targets(app, screens)
scheme.save_as(PATH, 'Screens', true)
puts "已生成 #{PATH}"
