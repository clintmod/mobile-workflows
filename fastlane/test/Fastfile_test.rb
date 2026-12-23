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

  def setup
    @env = ENV.to_h
    (SIGNING + STORE).each { |name| ENV[name] = "fake #{name}" }
    ENV["BUILD_NUMBER"] = "1790000000"
    ENV["GITHUB_SHA"] = "abc1234"
    ENV["sigh_#{APP_ID}_appstore_team-id"] = "TEAM123456"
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

  def test_ci_builds_never_create_certificates
    run_lane("ios build")
    assert_equal true, $calls.find { |_, action| action == :match }.last[:readonly]
  end

  def test_a_missing_secret_stops_the_build_before_it_starts
    ENV["MATCH_PASSWORD"] = ""
    error = assert_raise(RuntimeError) { run_lane("ios build") }
    assert_equal "Missing: MATCH_PASSWORD", error.message
    assert_empty $calls
  end

  def test_promoting_never_builds_signs_or_uploads_a_file
    SIGNING.each { |name| ENV.delete(name) }
    ["ios promote", "android promote"].each { |name| run_lane(name) }
    assert_empty actions & %i[match build_app sh upload_to_testflight]
    assert_empty $calls.flat_map { |call| call.last.keys } & %i[ipa aab apk]
  end

  # Without a number, build_number would make a new one up.
  def test_promoting_needs_a_build_number
    ENV.delete("BUILD_NUMBER")
    ["ios promote", "android promote"].each do |name|
      assert_raise_message(/Missing: .*BUILD_NUMBER/) { run_lane(name) }
    end
    assert_empty $calls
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
