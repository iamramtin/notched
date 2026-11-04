import Foundation
import NotchAtlasCore

// The app's Unix socket: one JSON message per line each way. The folder is 0700 and the socket 0600, and the server
// drops a connection from another user before reading from it. POSIX only, so the client builds on Linux too.
#if canImport(Darwin)
  import Darwin
#elseif canImport(Glibc)
  import Glibc
#endif

#if canImport(Darwin)
  private let streamType = SOCK_STREAM
#else
  private let streamType = Int32(SOCK_STREAM.rawValue)
#endif

/// The longest line either side accepts: 1 MiB.
public let maxLineBytes = 1 << 20

/// Connections served at once; more are closed unread.
public let maxConnections = 32

/// How long the server waits for a client's next line before closing the connection, in seconds.
public let idleSeconds = 60

/// Where the app listens: `~/Library/Application Support/Notched/notched.sock`, or `NOTCHED_SOCKET` when set.
public func socketURL(
  home: URL = FileManager.default.homeDirectoryForCurrentUser,
  environment: [String: String] = ProcessInfo.processInfo.environment
) -> URL {
  if let s = environment["NOTCHED_SOCKET"], !s.isEmpty { return URL(fileURLWithPath: s) }
  return home.appendingPathComponent("Library/Application Support/Notched/notched.sock")
}

/// The process on the other end of a connection.
public struct Peer: Sendable {
  public let uid: UInt32
  public let pid: Int32
  /// The peer's audit token (macOS), for checking its code signature.
  public let auditToken: [UInt8]?
}

private func address(_ path: String) throws -> sockaddr_un {
  var addr = sockaddr_un()
  addr.sun_family = sa_family_t(AF_UNIX)
  let bytes = Array(path.utf8)
  guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else {
    throw AtlasError(.file, "the socket path is too long: \(path)")
  }
  withUnsafeMutableBytes(of: &addr.sun_path) { raw in
    raw.copyBytes(from: bytes)
    raw[bytes.count] = 0
  }
  #if canImport(Darwin)
    addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
  #endif
  return addr
}

private func connectTo(_ path: String) throws -> Int32 {
  var addr = try address(path)
  let fd = socket(AF_UNIX, streamType, 0)
  guard fd >= 0 else { throw AtlasError(.file, "cannot make a socket: \(String(cString: strerror(errno)))") }
  let r = withUnsafePointer(to: &addr) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
  }
  guard r == 0 else {
    let e = errno
    close(fd)
    throw POSIXError(POSIXErrorCode(rawValue: e) ?? .ECONNREFUSED)
  }
  noSigPipe(fd)
  return fd
}

private func noSigPipe(_ fd: Int32) {
  #if canImport(Darwin)
    var on: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
  #endif
}

private func sendAll(_ fd: Int32, _ bytes: [UInt8]) -> Bool {
  #if canImport(Darwin)
    let flags: Int32 = 0
  #else
    let flags = Int32(MSG_NOSIGNAL)
  #endif
  var sent = 0
  while sent < bytes.count {
    let n = bytes[sent...].withUnsafeBytes { send(fd, $0.baseAddress, $0.count, flags) }
    if n < 0 && errno == EINTR { continue }
    guard n > 0 else { return false }
    sent += n
  }
  return true
}

/// Reads lines from a socket, keeping what follows a newline for the next call.
private struct LineReader {
  let fd: Int32
  var buffer: [UInt8] = []

  /// The next line without its newline; nil at the end, on an error, or past `maxLineBytes`.
  mutating func next() -> [UInt8]? {
    var chunk = [UInt8](repeating: 0, count: 64 * 1024)
    while true {
      if let nl = buffer.firstIndex(of: 0x0a) {
        let line = Array(buffer[..<nl])
        buffer.removeSubrange(...nl)
        return line
      }
      guard buffer.count <= maxLineBytes else { return nil }
      let n = chunk.withUnsafeMutableBytes { recv(fd, $0.baseAddress, $0.count, 0) }
      if n < 0 && errno == EINTR { continue }
      guard n > 0 else { return nil }
      buffer += chunk[..<n]
    }
  }
}

private func peer(_ fd: Int32) -> Peer? {
  #if canImport(Darwin)
    var uid: uid_t = 0
    var gid: gid_t = 0
    guard getpeereid(fd, &uid, &gid) == 0 else { return nil }
    var pid: pid_t = 0
    var len = socklen_t(MemoryLayout<pid_t>.size)
    getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &len)
    var token = [UInt8](repeating: 0, count: 32)
    var tlen = socklen_t(32)
    let ok = token.withUnsafeMutableBytes { getsockopt(fd, SOL_LOCAL, LOCAL_PEERTOKEN, $0.baseAddress, &tlen) } == 0
    return Peer(uid: uid, pid: pid, auditToken: ok ? token : nil)
  #else
    // struct ucred, which Glibc declares only with _GNU_SOURCE
    var cred: (pid: Int32, uid: UInt32, gid: UInt32) = (0, 0, 0)
    var len = socklen_t(MemoryLayout<(Int32, UInt32, UInt32)>.size)
    guard getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &cred, &len) == 0 else { return nil }
    return Peer(uid: cred.uid, pid: cred.pid, auditToken: nil)
  #endif
}

/// Listens on a Unix socket and answers each line with the handler's reply. Each connection is served on its own
/// thread, one request at a time; connections from another user are closed unread.
public final class LineServer: @unchecked Sendable {
  public typealias Handler = @Sendable (Peer, [UInt8]) async -> [UInt8]
  public let url: URL
  private let handler: Handler
  private let lock = NSLock()
  /// The write end of the pipe that wakes the accept loop to stop; -1 when not running.
  private var wakeWrite: Int32 = -1
  private var connections = 0

  public init(url: URL, handler: @escaping Handler) {
    self.url = url
    self.handler = handler
  }

  /// Makes the folder (0700), takes over a stale socket, and starts accepting. Fails when another process is already
  /// listening on the socket. An existing folder is made 0700 only when it is the app's own; any other one, such as
  /// one `NOTCHED_SOCKET` names, is left as it is, and the socket's own 0600 protects it.
  public func start() throws {
    let dir = url.deletingLastPathComponent()
    let existed = FileManager.default.fileExists(atPath: dir.path)
    do {
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    } catch {
      throw AtlasError(.file, "cannot create \(dir.path): \(error.localizedDescription)")
    }
    let own = socketURL(environment: [:]).deletingLastPathComponent().standardizedFileURL
    if !existed || dir.standardizedFileURL == own {
      guard chmod(dir.path, 0o700) == 0 else { throw AtlasError(.file, "cannot make \(dir.path) private") }
    }
    if FileManager.default.fileExists(atPath: url.path) {
      if let other = try? connectTo(url.path) {
        close(other)
        throw AtlasError(.file, "another process is listening on \(url.path)")
      }
      unlink(url.path)
    }
    var addr = try address(url.path)
    let s = socket(AF_UNIX, streamType, 0)
    guard s >= 0 else { throw AtlasError(.file, "cannot make a socket: \(String(cString: strerror(errno)))") }
    let bound = withUnsafePointer(to: &addr) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
    guard bound == 0, chmod(url.path, 0o600) == 0, listen(s, 16) == 0 else {
      let message = String(cString: strerror(errno))
      close(s)
      throw AtlasError(.file, "cannot listen on \(url.path): \(message)")
    }
    var pipeEnds: [Int32] = [-1, -1]
    guard pipe(&pipeEnds) == 0 else {
      close(s)
      unlink(url.path)
      throw AtlasError(.file, "cannot make a pipe: \(String(cString: strerror(errno)))")
    }
    lock.withLock { wakeWrite = pipeEnds[1] }
    let wakeRead = pipeEnds[0]
    let t = Thread { [self] in acceptLoop(s, wake: wakeRead) }
    t.name = "notched socket"
    t.start()
  }

  /// Stops accepting and removes the socket. Connections being served finish their request. The accept loop closes
  /// the listening socket itself, so its descriptor can't be reused while the loop still waits on it.
  public func stop() {
    let w = lock.withLock {
      let w = wakeWrite
      wakeWrite = -1
      return w
    }
    guard w >= 0 else { return }
    unlink(url.path)
    var byte: UInt8 = 1
    _ = write(w, &byte, 1)
    close(w)
  }

  private func acceptLoop(_ s: Int32, wake: Int32) {
    defer {
      close(s)
      close(wake)
    }
    while true {
      var fds = [pollfd(fd: s, events: Int16(POLLIN), revents: 0), pollfd(fd: wake, events: Int16(POLLIN), revents: 0)]
      let ready = poll(&fds, 2, -1)
      if ready < 0 && errno == EINTR { continue }
      guard ready > 0, fds[1].revents == 0 else { break }
      guard fds[0].revents & Int16(POLLIN) != 0 else { break }
      let c = accept(s, nil, nil)
      if c < 0 {
        switch errno {
        case EINTR, EAGAIN, ECONNABORTED: continue
        case EMFILE, ENFILE, ENOBUFS, ENOMEM:
          // out of descriptors or memory for now: wait for connections to close, then go on
          usleep(100_000)
          continue
        default: break
        }
        break
      }
      noSigPipe(c)
      guard let p = peer(c), p.uid == getuid() else {
        close(c)
        continue
      }
      guard
        lock.withLock({ () -> Bool in
          guard connections < maxConnections else { return false }
          connections += 1
          return true
        })
      else {
        close(c)
        continue
      }
      var tv = timeval()
      tv.tv_sec = numericCast(idleSeconds)
      setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
      let t = Thread { [self] in
        serve(c, p)
        lock.withLock { connections -= 1 }
      }
      t.name = "notched client"
      t.start()
    }
  }

  private func serve(_ c: Int32, _ p: Peer) {
    defer { close(c) }
    var reader = LineReader(fd: c)
    while let line = reader.next() {
      if line.allSatisfy({ $0 == 0x20 || $0 == 0x0d || $0 == 0x09 }) { continue }
      let reply = Box()
      let done = DispatchSemaphore(value: 0)
      let handler = self.handler
      Task.detached {
        reply.bytes = await handler(p, line)
        done.signal()
      }
      done.wait()
      guard sendAll(c, reply.bytes) else { return }
    }
    if reader.buffer.count > maxLineBytes,
      let r = try? RPC.line(RPC.failure(id: .null, .parse, "the line is over 1 MiB"))
    {
      _ = sendAll(c, r)
    }
  }
}

private final class Box: @unchecked Sendable {
  var bytes: [UInt8] = []
}

/// Why a call to the app did not get a reply.
public enum CallFailure: Error, Sendable {
  /// No app is listening.
  case unreachable(String)
  /// The app answered with a failure, or the exchange broke.
  case failed(AtlasError)

  public var exitStatus: ExitStatus {
    switch self {
    case .unreachable: return .unreachable
    case .failed(let e): return ExitStatus(e)
    }
  }

  public var message: String {
    switch self {
    case .unreachable(let m): return m
    case .failed(let e): return e.message
    }
  }

  public var code: String {
    switch self {
    case .unreachable: return "unreachable"
    case .failed(let e): return e.code.rawValue
    }
  }
}

/// Calls one of the app's methods and waits up to `timeout` seconds for the reply.
public func callApp(_ method: Method, params: JSONValue = .object([:]), socket url: URL = socketURL(), timeout: Double)
  -> Result<JSONValue, CallFailure>
{
  let fd: Int32
  do {
    fd = try connectTo(url.path)
  } catch {
    return .failure(.unreachable("the Notched app is not running (no app listening on \(url.path))"))
  }
  defer { close(fd) }
  var tv = timeval()
  tv.tv_sec = numericCast(Int(timeout))
  tv.tv_usec = numericCast(Int((timeout - timeout.rounded(.down)) * 1e6))
  setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
  let request: [UInt8]
  do {
    request = try RPC.line(RPC.request(id: 1, method: method, params: params))
  } catch {
    return .failure(.failed(AtlasError(.usage, "cannot encode the request: \(error)")))
  }
  guard sendAll(fd, request) else {
    return .failure(.unreachable("the Notched app closed the connection"))
  }
  var reader = LineReader(fd: fd)
  guard let line = reader.next() else {
    if errno == EAGAIN || errno == EWOULDBLOCK {
      return .failure(.failed(AtlasError(.timeout, "no reply from the Notched app within \(Int(timeout)) s")))
    }
    return .failure(.failed(AtlasError(.capture, "the Notched app closed the connection without replying")))
  }
  guard let reply = try? JSONValue.parse(line) else {
    return .failure(.failed(AtlasError(.capture, "the Notched app sent a reply that is not JSON")))
  }
  return RPC.outcome(reply).mapError { .failed($0) }
}
