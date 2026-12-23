# Runs every lane against stubs, in seconds. Ruby only finds a typo when it reaches that line,
# and for a Fastfile that's usually the middle of a release.
#
#   mise run test
#   UPDATE_SNAPSHOT=1 mise run test   after changing a lane on purpose
require "test/unit"
require "fastlane"
require_relative "stubbed_fastlane_api"

Dir.chdir(__dir__) { load "../Fastfile" } # from here, so it reads the Appfile next to this test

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
    "ios promote" => ["VERSION", "BUILD_NUMBER", *API_KEY],
    "android build" => KEYSTORE,
    "android upload" => ["PLAY_JSON_KEY"],
    "android promote" => %w[VERSION BUILD_NUMBER PLAY_JSON_KEY ROLLOUT]
  }.freeze

  def setup
    @env = ENV.to_h
    $sh_output = ->(command) { command.first == "keytool" ? certificate("upload key") : "" }
    (SIGNING + STORE).each { |name| ENV[name] = "fake #{name}" }
    ENV["BUILD_NUMBER"] = "1790000000"
    ENV["GITHUB_SHA"] = "abc1234"
    ENV["sigh_com.example.app_appstore_team-id"] = "TEAM123456"
    ENV["VERSION"] = "1.2.3"
    ENV["ROLLOUT"] = "5"
    ENV.delete("PLAY_RELEASE_STATUS")
    $calls.clear
  end

  def teardown = ENV.replace(@env)

  def test_lanes_match_the_snapshot
    $lanes.each_key { |name| run_lane(name) }
    File.write(SNAPSHOT, transcript) if ENV["UPDATE_SNAPSHOT"]
    assert_equal File.read(SNAPSHOT), transcript, "If you meant to change a lane, run this again with UPDATE_SNAPSHOT=1"
  end

  # The stubs accept anything, so ask the real Fastlane whether each option exists.
  def test_every_option_exists
    $lanes.each_key { |name| run_lane(name) }
    Fastlane.load_actions
    $calls.each do |lane, action, _, options|
      next if %i[sh cp].include?(action)

      known = Fastlane::Actions.action_class_ref(action.to_s).available_options.map(&:key)
      assert_empty options.keys - known, "#{lane}: #{action} doesn't have these options"
    end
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

  def test_a_laptop_build_finds_its_own_commit
    ENV.delete("GITHUB_SHA")
    run_lane("android build")
    assert_include $calls.first[2], "--dart-define=GIT_SHA=def5678"
  end

  def test_promoting_never_builds_signs_or_uploads_a_file
    SIGNING.each { |name| ENV.delete(name) }
    ["ios promote", "android promote"].each { |name| run_lane(name) }
    assert_empty actions & %i[match build_app sh upload_to_testflight]
    assert_empty $calls.flat_map { |call| call.last.keys } & %i[ipa aab apk]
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
