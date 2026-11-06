import NotchedCore
import Testing

@Test func versionIsSemantic() {
  let parts = Notched.version.split(separator: ".")
  #expect(parts.count == 3 && parts.allSatisfy { Int($0) != nil })
}
