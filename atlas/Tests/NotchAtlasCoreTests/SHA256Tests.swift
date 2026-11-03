import Foundation
import NotchAtlasCore
import Testing

#if canImport(CryptoKit)
  import CryptoKit
  private typealias CK = CryptoKit.SHA256
#endif

private typealias Hash = NotchAtlasCore.SHA256

/// The `Len`, `Msg`, `MD` records of a NIST CAVP response file.
private func nistRecords(_ name: String) throws -> [(bits: Int, message: [UInt8], digest: String)] {
  let url = try #require(Bundle.module.url(forResource: name, withExtension: "rsp", subdirectory: "Resources/NIST"))
  let text = try String(contentsOf: url, encoding: .utf8)
  var out: [(Int, [UInt8], String)] = []
  var bits = 0
  var message: [UInt8] = []
  for line in text.split(whereSeparator: \.isNewline) {
    let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
    guard parts.count == 2 else { continue }
    switch parts[0] {
    case "Len": bits = Int(parts[1]) ?? -1
    case "Msg": message = hexBytes(parts[1])
    case "MD": out.append((bits, bits == 0 ? [] : message, parts[1]))
    default: break
    }
  }
  return out
}

private func hexBytes(_ s: String) -> [UInt8] {
  var out: [UInt8] = []
  var chars = Array(s.utf8)[...]
  while chars.count >= 2 {
    out.append(UInt8(String(decoding: chars.prefix(2), as: UTF8.self), radix: 16)!)
    chars = chars.dropFirst(2)
  }
  return out
}

@Suite struct SHA256Tests {
  @Test func shortMessages() throws {
    let records = try nistRecords("SHA256ShortMsg")
    #expect(records.count == 65)
    for r in records { #expect(Hash.hash(r.message).hex == r.digest, "Len \(r.bits)") }
  }

  @Test func longMessages() throws {
    let records = try nistRecords("SHA256LongMsg")
    #expect(records.count == 64)
    for r in records { #expect(Hash.hash(r.message).hex == r.digest, "Len \(r.bits)") }
  }

  /// SHAVS Monte Carlo: 100 checkpoints, each 1000 chained hashes of the last three digests.
  @Test func monteCarlo() throws {
    let url = try #require(
      Bundle.module.url(forResource: "SHA256Monte", withExtension: "rsp", subdirectory: "Resources/NIST"))
    let text = try String(contentsOf: url, encoding: .utf8)
    var seed: [UInt8] = []
    var expected: [String] = []
    for line in text.split(whereSeparator: \.isNewline) {
      let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
      guard parts.count == 2 else { continue }
      if parts[0] == "Seed" { seed = hexBytes(parts[1]) }
      if parts[0] == "MD" { expected.append(parts[1]) }
    }
    #expect(expected.count == 100)
    for checkpoint in expected {
      var md = [seed, seed, seed]
      for _ in 3..<1003 {
        let next = Hash.hash(md[0] + md[1] + md[2]).bytes
        md = [md[1], md[2], next]
      }
      seed = md[2]
      #expect(Hash.Digest(bytes: seed).hex == checkpoint)
    }
  }

  @Test func incrementalUpdatesMatchOneShot() {
    let message = Array("The quick brown fox jumps over the lazy dog, repeatedly and at length.".utf8)
    for split in [0, 1, 55, 56, 63, 64, 65, message.count] where split <= message.count {
      var h = Hash()
      h.update(message[..<split])
      h.update(message[split...])
      #expect(h.finalize() == Hash.hash(message), "split at \(split)")
    }
  }

  @Test func prefixedForm() {
    #expect(
      Hash.hash(Array("abc".utf8)).prefixed
        == "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
  }

  #if canImport(CryptoKit)
    /// Random lengths around block boundaries and up to several blocks, seeded so failures reproduce.
    @Test func agreesWithCryptoKit() {
      var rng = SplitMix64(seed: 0x5eed)
      for _ in 0..<2000 {
        let length = Int(rng.next() % 700)
        let message = (0..<length).map { _ in UInt8(truncatingIfNeeded: rng.next()) }
        let reference = CK.hash(data: Data(message)).map { $0 }
        #expect(Hash.hash(message).bytes == reference, "length \(length)")
      }
    }
  #endif
}
