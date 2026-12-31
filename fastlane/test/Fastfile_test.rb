# Runs every lane against stubs, in seconds. Ruby only finds a typo when it reaches that line,
# and for a Fastfile that's usually the middle of a release.
#
#   mise run test
#   UPDATE_SNAPSHOT=1 mise run test   after changing a lane on purpose
require_relative "check_coverage" # has to come before test/unit
require "test/unit"
require "fastlane"
require "tmpdir"
REAL_WAIT = FastlaneCore::BuildWatcher.method(:wait_for_build_processing_to_be_complete)
require_relative "stubbed_fastlane_api"

load FASTFILE

class FastfileTest < Test::Unit::TestCase
  SNAPSHOT = File.join(__dir__, "snapshots", "Fastfile.txt")
  SIGNING = %w[MATCH_PASSWORD KEYSTORE_PATH KEYSTORE_PASSWORD KEY_ALIAS KEY_PASSWORD].freeze
  STORE = %w[ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_P8 PLAY_JSON_KEY].freeze

  API_KEY = %w[ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_P8].freeze
  KEYSTORE = %w[KEYSTORE_PATH KEYSTORE_PASSWORD KEY_ALIAS KEY_PASSWORD].freeze
  NEEDS = {
    "ios certificates" => ["MATCH_PASSWORD", *API_KEY],
    "ios build" => ["MATCH_PASSWORD"],
    "ios upload" => API_KEY,
    "ios check_processing" => ["VERSION", "BUILD_NUMBER", *API_KEY],
    "ios promote" => ["VERSION", "BUILD_NUMBER", *API_KEY],
    "android build" => KEYSTORE,
    "android upload" => ["PLAY_JSON_KEY"],
    "android promote" => %w[VERSION BUILD_NUMBER PLAY_JSON_KEY ROLLOUT]
  }.freeze

  # Read before the stub replaces it.
  WAIT_OPTIONS = REAL_WAIT.parameters.map(&:last).freeze

  # What makes an app one kind or the other is its files.
  APPS = {
    "Flutter" => %w[pubspec.yaml ios/Runner.xcodeproj ios/Runner.xcworkspace],
    "React Native" => %w[package.json ios/App.xcodeproj android/app],
    "Native" => %w[App.xcodeproj],
    "Kotlin Multiplatform" => %w[iosApp/iosApp.xcodeproj androidApp]
  }.freeze

  # Flutter and React Native have one set of source files, so their checks aren't for one platform.
  FRAMEWORK_CHECKS = ["lint", "test", "ios debug_build", "android debug_build"].freeze
  NATIVE_CHECKS = ["ios lint", "ios test", "android test"].freeze

  # Only package.json gets read. The others just have to be there.
  FILES = { "package.json" => '{ "dependencies": { "react-native": "0.89.1" } }' }.freeze

  def setup
    make_app("Flutter")
    @env = ENV.to_h
    $sh_output = ->(command) { command.first == "keytool" ? certificate("upload key") : "" }
    (SIGNING + STORE).each { |name| ENV[name] = "fake #{name}" }
    ENV["BUILD_NUMBER"] = "1790000000"
    ENV["GITHUB_SHA"] = "abc1234"
    ENV["sigh_com.example.app_appstore_team-id"] = "TEAM123456"
    ENV["VERSION"] = "1.2.3"
    ENV["ROLLOUT"] = "5"
    ENV.delete("PLAY_RELEASE_STATUS")
    $processing_state = "VALID"
    $processor = "arm64"
    TOPLEVEL_BINDING.receiver.instance_variable_set(:@build_number, nil) # the Fastfile remembers it
    $calls.clear
  end

  def teardown
    ENV.replace(@env)
    FileUtils.remove_entry($app)
  end

  def test_lanes_match_the_snapshot
    transcript = APPS.each_key.map do |kind|
      make_app(kind)
      $calls.clear
      lanes_for(kind).each { |name| run_lane(name) }
      "# #{kind} app\n\n#{self.transcript}"
    end.join("\n")
    File.write(SNAPSHOT, transcript) if ENV["UPDATE_SNAPSHOT"]
    assert_equal File.read(SNAPSHOT), transcript, "If you meant to change a lane, run this again with UPDATE_SNAPSHOT=1"
  end

  # The stubs accept anything, so ask the real Fastlane whether each option exists.
  def test_every_option_exists
    APPS.each_key do |kind|
      make_app(kind)
      lanes_for(kind).each { |name| run_lane(name) }
    end
    Fastlane.load_actions
    $calls.each do |lane, action, _, options|
      next if %i[sh cp].include?(action)

      if action == :wait_for_build_processing_to_be_complete # part of Fastlane, but not an action
        assert_empty options.keys - WAIT_OPTIONS, lane
        next
      end

      known = Fastlane::Actions.action_class_ref(action.to_s).available_options.map(&:key)
      assert_empty options.keys - known, "#{lane}: #{action} doesn't have these options"
    end
  end

  # An app imports this Fastfile, so a helper with the name of an action would replace that action
  # in the app's own lanes.
  def test_no_helper_has_the_name_of_a_fastlane_action
    helpers = Object.private_instance_methods(false).select do |name|
      Object.instance_method(name).source_location&.first == FASTFILE
    end
    assert_include helpers, :run_gradlew # so this fails if it stops finding them

    Fastlane.load_actions
    names = Fastlane::Actions.alias_actions.values.flatten.compact.map(&:to_sym)
    Fastlane::ActionsList.all_actions { |_action, name| names << name.to_sym }
    assert_empty helpers & names
  end

  def test_builds_do_not_need_the_store_login
    STORE.each { |name| ENV.delete(name) }
    ["ios build", "android build"].each { |name| run_lane(name) }
    assert_empty actions.grep(/upload|api_key/)
  end

  def test_uploads_do_not_need_the_signing_keys
    SIGNING.each { |name| ENV.delete(name) }
    ["ios upload", "android upload"].each { |name| run_lane(name) }
    assert_empty actions & %i[match build_app sh]
  end

  def test_builds_never_create_certificates
    run_lane("ios build")
    assert_equal true, $calls.find { |_, action| action == :match }.last[:readonly]
  end

  # GitHub passes a secret that isn't set as an empty string.
  def test_a_missing_setting_stops_a_lane_before_it_starts
    NEEDS.each do |lane, names|
      names.each do |name|
        value, ENV[name] = ENV[name], ""
        error = assert_raise(RuntimeError, "#{lane} without #{name}") { run_lane(lane) }
        assert_equal "Missing: #{name}", error.message, lane
        assert_empty $calls, lane
        ENV[name] = value
      end
    end
  end

  def test_an_app_signed_with_another_key_stops_the_build
    $sh_output = ->(command) { certificate(command.include?("-jarfile") ? "debug key" : "upload key") }
    assert_raise_message(/isn't signed with your upload key/) { run_lane("android build") }
  end

  def test_an_app_that_is_not_signed_stops_the_build
    $sh_output = ->(_command) { "Not a signed jar file" }
    assert_raise_message(/isn't signed with your upload key/) { run_lane("android build") }
  end

  def test_an_app_without_a_pubspec_needs_a_version
    ENV["VERSION"] = ""
    ["Native", "React Native", "Kotlin Multiplatform"].each do |kind|
      make_app(kind)
      ["ios build", "android build"].each do |lane|
        assert_raise_message("Missing: VERSION") { run_lane(lane) }
      end
    end
    assert_empty $calls
  end

  def test_gradle_runs_where_its_wrapper_is
    { "Native" => "", "React Native" => "/android", "Kotlin Multiplatform" => "" }.each do |kind, folder|
      make_app(kind)
      gradle_ran_in = nil
      $sh_output = lambda do |command|
        gradle_ran_in = Dir.pwd if command.first == "./gradlew"
        certificate("upload key")
      end
      run_lane("android build")
      assert_equal "#{File.realpath($app)}#{folder}", gradle_ran_in, kind
    end
  end

  # They would be new in every check, and Gradle would compile everything again.
  def test_only_a_release_gives_gradle_the_build_number_and_commit
    make_app("Native")
    ["android test", "android build"].each do |lane|
      ENV["BUILD_NUMBER"] = ENV["GIT_SHA"] = nil
      passed = nil
      $sh_output = lambda do |command|
        passed = [ENV["BUILD_NUMBER"], ENV["GIT_SHA"]] if command.first == "./gradlew"
        certificate("upload key")
      end
      run_lane(lane)
      if lane == "android test"
        assert_equal [nil, nil], passed
      else
        assert_match(/^\d+$/, passed.first)
        assert_equal "abc1234", passed.last
      end
    end
  end

  def test_a_native_app_does_not_get_the_checks_of_the_frameworks
    ["Native", "Kotlin Multiplatform"].each do |kind|
      make_app(kind)
      FRAMEWORK_CHECKS.each do |lane|
        assert_raise_message(/for Flutter and React Native/) { run_lane(lane) }
      end
    end
    assert_empty $calls
  end

  def test_checks_need_no_secrets
    (SIGNING + STORE + ["VERSION", "BUILD_NUMBER"]).each { |name| ENV.delete(name) }
    APPS.each_key do |kind|
      make_app(kind)
      (lanes_for(kind) & (FRAMEWORK_CHECKS + NATIVE_CHECKS)).each { |lane| run_lane(lane) }
    end
    assert_empty actions - %i[sh run_tests]
  end

  def test_ci_can_split_the_tests_of_flutter
    run_lane("test", { shards: 3, shard: 2 })
    assert_equal %w[flutter test --total-shards 3 --shard-index 2], $calls.last[2]
  end

  # Gradle skips the task for the other kind, and then no shared test runs on iOS at all.
  def test_kotlin_tests_run_on_the_processor_of_the_mac
    { "arm64" => "iosSimulatorArm64Test", "x86_64" => "iosX64Test" }.each do |processor, task|
      make_app("Kotlin Multiplatform")
      $processor = processor
      $calls.clear
      run_lane("ios test")
      assert_equal ["./gradlew", task], $calls.first[2]
    end
  end

  def test_checks_run_in_the_folder_of_the_app
    make_app("Flutter")
    ran_in = []
    $sh_output = ->(_command) { ran_in << Dir.pwd }
    ["lint", "test", "ios debug_build", "android debug_build"].each { |lane| run_lane(lane) }
    assert_equal [File.realpath($app)], ran_in.uniq
  end

  # A native app can have a package.json for its tools, like a commit hook.
  def test_a_package_json_alone_does_not_make_it_react_native
    make_app("Native")
    File.write("#{$app}/package.json", '{ "devDependencies": { "husky": "9.0.0" } }')
    run_lane("ios build")
    assert_equal "App.xcodeproj", $calls.last.last[:project]
    assert_not_include actions, :sh
  end

  def test_a_native_app_with_cocoapods_builds_its_workspace
    make_app("Native")
    FileUtils.touch("#{$app}/App.xcworkspace")
    run_lane("ios test")
    options = $calls.last.last
    assert_equal ["App.xcworkspace", "App"], [options[:workspace], options[:scheme]]
    assert_not_include options.keys, :project
  end

  def test_pods_are_installed_before_the_app_is_built
    { "Native" => "", "Kotlin Multiplatform" => "/iosApp" }.each do |kind, folder|
      ["ios test", "ios build"].each do |lane|
        make_app(kind)
        add_pods(folder)
        pods_ran_in = nil
        $sh_output = ->(command) { pods_ran_in = Dir.pwd if command == %w[bundle exec pod install --deployment] }
        $calls.clear
        run_lane(lane)
        assert_equal "#{File.realpath($app)}#{folder}", pods_ran_in, "#{kind}, #{lane}"
        pods = $calls.index { |_, _, command| command.include?("pod") }
        build = $calls.index { |_, action| %i[run_tests build_app].include?(action) }
        assert_operator pods, :<, build, "#{kind}, #{lane}"
      end
    end
  end

  # CocoaPods makes the workspace, so it isn't there yet when the lane starts.
  def test_an_app_with_pods_builds_its_workspace
    { "Native" => ["", "App"], "Kotlin Multiplatform" => ["/iosApp", "iosApp/iosApp"] }.each do |kind, (folder, path)|
      { "ios test" => :run_tests, "ios build" => :build_app }.each do |lane, action|
        make_app(kind)
        add_pods(folder)
        $sh_output = ->(command) { Dir.mkdir("#{$app}/#{path}.xcworkspace") if command.include?("pod") }
        $calls.clear
        run_lane(lane)
        options = $calls.find { |_, name| name == action }.last
        assert_equal "#{path}.xcworkspace", options[:workspace], "#{kind}, #{lane}"
        assert_not_include options.keys, :project
      end
    end
  end

  # In CI, BUNDLE_GEMFILE points at the lanes' Gemfile, which has no CocoaPods.
  def test_cocoapods_comes_from_the_gemfile_of_the_app
    make_app("Native")
    add_pods("")
    ENV["BUNDLE_GEMFILE"] = "/lanes/Gemfile"
    gemfile = "not run"
    $sh_output = ->(_command) { gemfile = ENV["BUNDLE_GEMFILE"] }
    run_lane("ios test")
    assert_nil gemfile
    assert_equal "/lanes/Gemfile", ENV["BUNDLE_GEMFILE"]
  end

  # A setting passed to xcodebuild reaches every target, and a pod can't be signed with a profile.
  def test_only_the_target_of_the_app_gets_the_profile
    make_app("Native")
    add_pods("")
    run_lane("ios build")
    signing = $calls.find { |_, action| action == :update_code_signing_settings }.last
    assert_equal ["App.xcodeproj", ["App"]], [signing[:path], signing[:targets]]
    assert_no_match(/SIGN|PROVISION|TEAM/, $calls.last.last[:xcargs])
  end

  # Flutter and React Native add native libraries in their own way.
  def test_flutter_and_react_native_do_not_get_a_pod_install
    ["Flutter", "React Native"].each do |kind|
      make_app(kind)
      add_pods("/ios")
      $calls.clear
      run_lane("ios build")
      assert_empty $calls.select { |_, _, args| args.include?("pod") }, kind
    end
  end

  def test_two_xcode_projects_stop_the_build
    make_app("Native")
    FileUtils.touch("#{$app}/Other.xcodeproj")
    assert_raise_message(/Expected one .xcodeproj next to fastlane/) { run_lane("ios test") }
    make_app("React Native")
    FileUtils.touch("#{$app}/ios/Other.xcodeproj")
    assert_raise_message(%r{Expected one .xcodeproj in ios/}) { run_lane("ios build") }
    make_app("Kotlin Multiplatform")
    FileUtils.touch("#{$app}/iosApp/Other.xcodeproj")
    assert_raise_message(%r{Expected one .xcodeproj in iosApp/}) { run_lane("ios test") }
  end

  def test_a_laptop_build_finds_its_own_commit
    ENV.delete("GITHUB_SHA")
    run_lane("android build")
    assert_include $calls.first[2], "--dart-define=GIT_SHA=def5678"
  end

  def test_a_laptop_build_uses_the_time_as_its_build_number
    ENV.delete("BUILD_NUMBER")
    before = Time.now.to_i
    run_lane("android build")
    number = $calls.first[2].grep(/^--build-number=/).first.delete_prefix("--build-number=")
    assert_match(/^\d+$/, number)
    assert_include before..Time.now.to_i, number.to_i
  end

  def test_an_app_without_an_identifier_stops_the_build
    File.write("#{$app}/fastlane/Appfile", "")
    assert_raise_message("Set app_identifier in fastlane/Appfile") { run_lane("ios build") }
    assert_not_include actions, :build_app
  end

  def test_promoting_never_builds_signs_or_uploads_a_file
    SIGNING.each { |name| ENV.delete(name) }
    ["ios promote", "android promote"].each { |name| run_lane(name) }
    assert_empty actions & %i[match build_app sh upload_to_testflight]
    assert_empty $calls.flat_map { |call| call.last.keys } & %i[ipa aab apk]
  end

  def test_a_build_that_apple_turns_down_fails
    $processing_state = "INVALID"
    assert_raise_message("Apple turned down build 1790000000: INVALID") { run_lane("ios check_processing") }
  end

  def test_rollout_is_from_1_to_100_percent
    { "5" => "0.05", "100" => "1.0" }.each do |percent, fraction|
      ENV["ROLLOUT"] = percent
      run_lane("android promote")
      assert_equal fraction, $calls.last.last[:rollout]
    end
    $calls.clear
    ["0", "0.05", "101", "-5", "five"].each do |percent|
      ENV["ROLLOUT"] = percent
      assert_raise_message(/from 1 to 100/) { run_lane("android promote") }
    end
    assert_empty $calls
  end

  private

  def make_app(kind)
    FileUtils.remove_entry($app) if $app && File.exist?($app)
    $app = Dir.mktmpdir
    ["fastlane", *APPS.fetch(kind)].each do |path|
      Dir.mkdir(File.dirname("#{$app}/#{path}")) unless File.exist?(File.dirname("#{$app}/#{path}"))
      path.end_with?("yaml", "json") ? File.write("#{$app}/#{path}", FILES[path]) : Dir.mkdir("#{$app}/#{path}")
    end
    FileUtils.copy_file(File.join(__dir__, "Appfile"), "#{$app}/fastlane/Appfile")
  end

  def add_pods(folder) = FileUtils.touch("#{$app}#{folder}/Podfile")

  def lanes_for(kind)
    return $lanes.keys - (["Flutter", "React Native"].include?(kind) ? NATIVE_CHECKS : FRAMEWORK_CHECKS)
  end

  def certificate(text) = "Owner: x\n-----BEGIN CERTIFICATE-----\n#{text}\n-----END CERTIFICATE-----\n"

  def actions = $calls.map { |_, action| action }

  def transcript
    $calls.chunk_while { |a, b| a.first == b.first }.map do |calls|
      lines = calls.map do |_, action, args, options|
        details = args.map(&:inspect) + options.map { |key, value| "#{key}: #{value.inspect}" }
        ["  #{action}", *details.map { |detail| "    #{detail}" }].join("\n")
      end
      "#{calls.first.first}\n#{lines.join("\n")}\n"
    end.join("\n")
  end
end
