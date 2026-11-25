import NotchedCore
import Testing

/// The semver.org 2.0 grammar: no leading zeros in the numbers, optional pre-release and build parts.
private func isSemanticVersion(_ text: String) -> Bool {
  let number = "(?:0|[1-9][0-9]*)"
  let identifier = "(?:0|[1-9][0-9]*|[0-9]*[a-zA-Z-][0-9a-zA-Z-]*)"
  let build = "[0-9a-zA-Z-]+"
  let pattern =
    "^\(number)\\.\(number)\\.\(number)(?:-\(identifier)(?:\\.\(identifier))*)?(?:\\+\(build)(?:\\.\(build))*)?$"
  return text.wholeMatch(of: try! Regex(pattern)) != nil
}

@Test func versionIsSemantic() {
  #expect(isSemanticVersion(Notched.version))
}

@Test(arguments: ["0.3.0", "1.0.0-rc.1+b.5", "10.20.30"])
func semanticVersionAccepts(_ text: String) {
  #expect(isSemanticVersion(text))
}

@Test(arguments: ["01.2.3", "1.2", "v1.2.3", "1.2.3-", "1.2.3-01"])
func semanticVersionRejects(_ text: String) {
  #expect(!isSemanticVersion(text))
}
