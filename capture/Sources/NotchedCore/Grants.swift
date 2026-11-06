// Which clients may capture. A client is identified by its code signature: its signing identifier and its leaf
// certificate, or for an ad hoc signature (no certificate), its code directory hash, which changes with every build.
// Grants live in the config file's [grants] table, one line per client:
//
//     [grants]
//     "com.iamramtin.notched.mcp@cert:3f2a9c0d1e4b5a67" = "allow"
//     "my-tool@cdhash:0b1c2d3e4f5a6b7c" = "deny"
//
// Clients signed with the same certificate as the app need no grant, except the app's own command line and MCP
// server: each acts for whoever runs it, a script or an agent, so the person grants each once like any other client.
// Reading status, the last result, and settings needs no grant either; captures, recordings, and changing a setting
// do.
import NotchAtlasCore

/// A client, as its code signature identifies it.
public struct ClientIdentity: Hashable, Sendable {
  /// The signing identifier, such as `notched-mcp` or `com.example.tool`.
  public let signingID: String
  /// The leaf certificate's SHA-256 in hex, when signed with a certificate.
  public let certificate: String?
  /// The code directory hash in hex, for an ad hoc signature.
  public let cdhash: String?
  /// The path of the program's main executable, as the code signature verifies it; for the prompt, not the key.
  public let executable: String?
  /// The leaf certificate's subject summary, such as "Developer ID Application: Name (TEAM)"; for the prompt, not the
  /// key. Nil for an ad hoc signature.
  public let signer: String?

  public init(
    signingID: String, certificate: String?, cdhash: String?, executable: String? = nil, signer: String? = nil
  ) {
    self.signingID = signingID
    self.certificate = certificate
    self.cdhash = cdhash
    self.executable = executable
    self.signer = signer
  }

  /// The client's key in [grants]: the signing identifier with the certificate's hash, or the code directory hash,
  /// shortened to 16 hex digits.
  public var key: String {
    if let c = certificate { return "\(signingID)@cert:\(c.prefix(16))" }
    return "\(signingID)@cdhash:\((cdhash ?? "unknown").prefix(16))"
  }

  /// A short name for prompts and pills: the command's own name for the app's command line and MCP server, otherwise
  /// the signing identifier's last part.
  public var name: String {
    switch signingID {
    case cliSigningID: return "notched"
    case mcpSigningID: return "notched-mcp"
    default: return String(signingID.split(separator: ".").last ?? Substring(signingID))
    }
  }
}

/// The signing identifiers of the command line and the MCP server in the app bundle.
public let cliSigningID = "com.iamramtin.notched.cli"
public let mcpSigningID = "com.iamramtin.notched.mcp"

/// The app's own helpers that still need a grant: signed like the app, each acts for whoever runs it, such as a script
/// or an agent with shell access, not for the person at the menu bar.
public let helpersNeedingGrant: Set<String> = [cliSigningID, mcpSigningID]

/// The grant prompt's explanation: who asks, for what, how long an answer lasts, and what the code signature
/// verifies about the client (its signer and its program), since the name is the client's own choice.
public func grantPrompt(_ client: ClientIdentity, for method: Method) -> String {
  let what = method == .configSet ? "change a setting" : "capture the screen"
  let who: String
  switch client.signingID {
  case cliSigningID:
    who =
      "The notched command line in Notched.app asks to \(what). Scripts and agents with shell access act through it."
  case mcpSigningID:
    who = "The notched-mcp server in Notched.app asks to \(what). Agents act through it."
  default:
    who = "\(client.signingID) asks to \(what)."
  }
  let lasts =
    client.certificate == nil
    ? "It has no signing certificate, so a rebuilt copy will ask again."
    : "It is signed with a certificate, so the answer outlasts rebuilds."
  let signer = client.signer ?? (client.certificate == nil ? "no certificate (ad hoc)" : "a certificate without a name")
  let verified = "Signed by: \(signer)\nProgram: \(client.executable ?? "unknown")"
  return "\(who) \(lasts)\n\n\(verified)\n\nGrants are listed in Settings and kept in the config file as \(client.key)."
}

public enum GrantDecision: String, Sendable {
  case allow
  case deny
}

/// Grants by client key, from a parsed config file's [grants] table; values that are not "allow" or "deny" are
/// skipped with a warning.
public func grants(from file: TOMLValue?) -> (grants: [String: GrantDecision], warnings: [String]) {
  guard let table = file?["grants"] else { return ([:], []) }
  guard let t = table.tableValue else { return ([:], ["grants: expected a [grants] table; no grants read"]) }
  var out: [String: GrantDecision] = [:]
  var warnings: [String] = []
  for (k, v) in t {
    if let d = v.stringValue.flatMap(GrantDecision.init(rawValue:)) {
      out[k] = d
    } else {
      warnings.append("grants.\(k): expected \"allow\" or \"deny\", not \(v.text); ignored")
    }
  }
  return (out, warnings)
}

/// Whether a method needs a grant: anything that captures the screen or changes a setting does.
public func needsGrant(_ method: Method) -> Bool {
  switch method {
  case .capture, .recordStart, .recordStop, .configSet: return true
  case .status, .configGet, .last: return false
  }
}

public enum Authorisation: Equatable, Sendable {
  case allowed
  case denied(String)
  /// No grant yet: the app asks.
  case ask
}

/// Whether a client may call `method`.
/// - Parameters:
///   - sameSigner: the client is signed with the app's own certificate; enough for any client but the helpers in
///     `helpersNeedingGrant`.
public func authorise(
  _ method: Method, client: ClientIdentity?, sameSigner: Bool, grants: [String: GrantDecision]
) -> Authorisation {
  guard needsGrant(method) else { return .allowed }
  guard let client else { return .denied("the client has no valid code signature") }
  if sameSigner && !helpersNeedingGrant.contains(client.signingID) { return .allowed }
  switch grants[client.key] {
  case .allow: return .allowed
  case .deny: return .denied("\(client.name) is denied in [grants] (\(client.key))")
  case nil: return .ask
  }
}

/// Whether a method starts a capture or a recording, which the app carries out one at a time.
public func startsACapture(_ method: Method) -> Bool {
  switch method {
  case .capture, .recordStart: return true
  case .recordStop, .status, .configGet, .configSet, .last: return false
  }
}

/// The refusal for a method that starts a capture while the app is busy with one; nil otherwise.
public func busyRefusal(_ method: Method, busy: Bool) -> AtlasError? {
  guard busy, startsACapture(method) else { return nil }
  return AtlasError(.capture, "Notched is busy with another capture")
}

/// What the app does with a request before carrying it out.
public enum Admission: Equatable, Sendable {
  case allow
  case refuse(AtlasError)
  /// No grant yet: the app asks the person about this client, then decides again with `refusal(after:for:busy:)`.
  case ask(ClientIdentity)
}

/// The decision on a request from `client`: a capture while the app is busy is refused before any prompt, so a grant
/// is never asked for over the overlay or a countdown; then the grants decide, or the person is asked.
public func admission(
  for method: Method, client: ClientIdentity?, sameSigner: Bool, grants: [String: GrantDecision], busy: Bool
) -> Admission {
  if let refused = busyRefusal(method, busy: busy) { return .refuse(refused) }
  switch authorise(method, client: client, sameSigner: sameSigner, grants: grants) {
  case .allowed: return .allow
  case .denied(let why): return .refuse(AtlasError(.permission, why))
  case .ask:
    guard let client else { return .refuse(AtlasError(.permission, "the client has no valid code signature")) }
    return .ask(client)
  }
}

/// The person's answer to the grant prompt.
public enum GrantAnswer: Equatable, Sendable {
  case allow
  case allowOnce
  case deny

  /// What the answer records in [grants]: Allow and Deny; Allow Once nothing, so the next request asks again.
  public var saved: GrantDecision? {
    switch self {
    case .allow: return .allow
    case .allowOnce: return nil
    case .deny: return .deny
    }
  }
}

/// The refusal once the person has answered, or nil when the request goes ahead: Deny refuses; Allow and Allow Once
/// admit the request unless a capture started while the prompt was up, in which the app ran its own event loop.
public func refusal(after answer: GrantAnswer, for method: Method, busy: Bool) -> AtlasError? {
  guard answer != .deny else { return AtlasError(.permission, "the client was not allowed to capture") }
  return busyRefusal(method, busy: busy)
}
