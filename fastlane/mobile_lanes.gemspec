# Apps install this from git, at a version tag of this repo. It isn't on rubygems.org.
Gem::Specification.new do |spec|
  spec.name = "mobile_lanes"
  spec.version = "1.0.0" # not used: the git tag is the version
  spec.summary = "The Fastlane lanes every app shares"
  spec.authors = ["clintmod"]
  spec.license = "MIT"
  spec.homepage = "https://github.com/clintmod/mobile-workflows"
  spec.files = ["Fastfile", "lib/mobile_lanes.rb"]
  spec.required_ruby_version = ">= 3.4"

  spec.add_dependency "fastlane", "2.243.0" # so every app gets the same Fastlane too
end
