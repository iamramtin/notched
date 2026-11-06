import Foundation
import NotchAtlasCore
import NotchedCapture
import NotchedCore
import Testing

@Suite struct ClientTests {
  /// A connection from this process is identified as this process, by its audit token.
  @Test func aPeerIsIdentifiedByItsSignature() async throws {
    let own = try #require(ownIdentity())
    #expect(!own.signingID.isEmpty)
    #expect(own.certificate != nil || own.cdhash != nil)
    let url = URL(fileURLWithPath: "/tmp/nt-\(UUID().uuidString.prefix(8))/s.sock")
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let seen = Seen()
    let server = LineServer(url: url) { peer, line in
      seen.set(peer.auditToken.flatMap(clientIdentity(auditToken:)))
      return await RPC.respond(to: line) { _ in .success(.null) }
    }
    try server.start()
    defer { server.stop() }
    _ = await offPool { callApp(.status, socket: url, timeout: 5) }
    #expect(seen.value == own)
    // the verified detail for the prompt: the program on disk, and the certificate's name when there is one
    let executable = try #require(own.executable)
    #expect(
      URL(fileURLWithPath: executable).resolvingSymlinksInPath()
        == Bundle.main.executableURL?.resolvingSymlinksInPath(), "\(executable)")
    #expect((own.signer != nil) == (own.certificate != nil))
    #expect(sameSigner(own, own) == (own.certificate != nil))
    #expect(!sameSigner(ClientIdentity(signingID: "a", certificate: nil, cdhash: "1"), own))
  }

  @Test func grantsAreKeptInTheConfigFile() throws {
    let home = try scratch()
    defer { try? FileManager.default.removeItem(at: home) }
    let store = ConfigStore(home: home)
    try store.setGrant("tool@cdhash:0011223344556677", .allow)
    try store.setGrant("other@cert:8899aabbccddeeff", .deny)
    #expect(store.grants() == ["tool@cdhash:0011223344556677": .allow, "other@cert:8899aabbccddeeff": .deny])
    try store.setGrant("other@cert:8899aabbccddeeff", nil)
    #expect(store.grants() == ["tool@cdhash:0011223344556677": .allow])
    #expect(store.settings(environment: [:]).warnings.isEmpty)
  }
}

private final class Seen: @unchecked Sendable {
  private let lock = NSLock()
  private var v: ClientIdentity?
  func set(_ x: ClientIdentity?) { lock.withLock { v = x } }
  var value: ClientIdentity? { lock.withLock { v } }
}

/// Runs blocking work, such as a socket call or a child process, on a thread of its own: blocking a shared
/// concurrency thread could starve the in-process test server, whose handler needs one to reply.
func offPool<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
  await withCheckedContinuation { c in Thread { c.resume(returning: body()) }.start() }
}
