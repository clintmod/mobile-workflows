# Fails the run if a test never reached some line or branch of the Fastfile, because a typo there
# would wait for a release. It only shows that the code ran, not that a real build works.
# Load this before test/unit: Ruby runs at_exit blocks last to first, and this one goes after the tests.
require "coverage"

FASTFILE = File.expand_path("../Fastfile", __dir__)
RUNNING_EVERY_TEST = ARGV.empty? # not with something like `-n test_name`

def missed_lines(coverage)
  numbered = coverage[:lines].each_with_index.map { |runs, index| [index + 1, runs] }
  return numbered.select { |_line, runs| runs == 0 }.map { |line, _runs| "line #{line}" }
end

# Ruby lists each `if` with its branches, and a branch as [type, id, first line, ...].
def missed_branches(coverage)
  branches = coverage[:branches].values.flat_map(&:to_a)
  return branches.select { |_branch, runs| runs == 0 }.map { |branch, _runs| "the `#{branch[0]}` branch on line #{branch[2]}" }
end

Coverage.start(lines: true, branches: true)

at_exit do
  tests_passed = $!.nil? || ($!.is_a?(SystemExit) && $!.success?)
  if tests_passed && RUNNING_EVERY_TEST
    coverage = Coverage.result.fetch(FASTFILE)
    missed = missed_lines(coverage) + missed_branches(coverage)
    abort "\n\nNo test reaches these parts of fastlane/Fastfile: #{missed.join(', ')}" unless missed.empty?
    puts "The tests reach every line and branch of fastlane/Fastfile"
  end
end
