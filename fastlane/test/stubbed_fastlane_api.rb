# Stands in for Fastlane so the Fastfile can run without building or uploading anything.
# Each action writes down how it was called. An action that isn't listed here is an error,
# so a mistyped name fails the test.
require "etc"
require "fileutils"

$calls = [] # [lane, action, positional arguments, options]
$lanes = {}
$app = nil # the folder of a made-up app
$sh_output = ->(_command) { "" } # what a shell command prints. A test can change it

module UI
  def self.user_error!(message) = raise(message)
end

module SharedValues
  MATCH_PROVISIONING_PROFILE_MAPPING = :match_profiles
end

ACTIONS = %i[
  app_store_connect_api_key build_app match run_tests setup_ci sh
  update_code_signing_settings upload_to_app_store upload_to_play_store upload_to_testflight
].freeze

# Only on the object the Fastfile runs in. On every object, `match` breaks Ruby's option parser.
ACTIONS.each do |action|
  define_singleton_method(action) do |*args, **options|
    $calls << [$lane, action, args, options]
    $sh_output.call(args) if action == :sh
  end
end

# What Apple says about an upload. A test can change it.
$processing_state = "VALID"

def (Spaceship::ConnectAPI::App).find(app_id) = Struct.new(:id).new("Apple's ID for #{app_id}")

def (FastlaneCore::BuildWatcher).wait_for_build_processing_to_be_complete(**options)
  $calls << [$lane, :wait_for_build_processing_to_be_complete, [], options]
  return Struct.new(:processing_state).new($processing_state)
end

def FileUtils.mkdir_p(_dir) = nil
def FileUtils.cp(from, to) = $calls << [$lane, :cp, [from, to], {}]

def desc(_text) = nil
def last_git_commit = { commit_hash: "def5678" }
def lane_context = { match_profiles: Hash.new { |_, app_id| "match AppStore #{app_id}" } }

# What kind of processor the Mac has. A test can change it.
$processor = "arm64"

def Etc.uname = { machine: $processor }

def platform(name)
  $platform = name
  yield
  $platform = nil
end

# Lanes are kept until a test runs them. One lane can call another like a method.
def lane(name, &block)
  $lanes[[$platform, name].compact.join(" ")] = block
  define_singleton_method(name) { $lanes.fetch("#{$lane.split.first} #{name}").call }
end

def run_lane(name, options = {})
  $lane = name
  Dir.chdir("#{$app}/fastlane") { $lanes.fetch(name).call(options) } # Fastlane runs lanes from this folder
end
