import NotchAtlasCore
import Testing

@Test func versionIsSemantic() {
  let parts = NotchAtlas.version.split(separator: ".")
  #expect(parts.count == 3 && parts.allSatisfy { Int($0) != nil })
}
