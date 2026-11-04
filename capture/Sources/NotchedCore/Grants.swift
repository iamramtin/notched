// Which clients may capture. A client is identified by its code signature: its signing identifier and its leaf
// certificate, or for an ad hoc signature (no certificate), its code directory hash, which changes with every build.
// Grants live in the config file's [grants] table, one line per client:
//
//     [grants]
//     "com.iamramtin.notched.mcp@cert:3f2a9c0d1e4b5a67" = "allow"
//     "my-tool@cdhash:0b1c2d3e4f5a6b7c" = "deny"
//
// Clients signed with the same certificate as the app need no grant, except the capture MCP server: it acts for
// agents, so the person grants it once like any other client. Reading status, the last result, and settings needs no
// grant either; captures, recordings, and changing a setting do.
import NotchAtlasCore

/// A client, as its code signature identifies it.
public struct ClientIdentity: Hashable, Sendable {
  /// The signing identifier, such as `notched-mcp` or `com.example.tool`.
  public let signingID: String
  /// The leaf certificate's SHA-256 in hex, when signed with a certificate.
  public let certificate: String?
  /// The code directory hash in hex, for an ad hoc signature.
  public let cdhash: String?

  public init(signingID: String, certificate: String?, cdhash: String?) {
    self.signingID = signingID
    self.certificate = certificate
    self.cdhash = cdhash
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
///   - sameSigner: the client is signed with the app's own certificate; enough for any client but the MCP server.
public func authorise(
  _ method: Method, client: ClientIdentity?, sameSigner: Bool, grants: [String: GrantDecision]
) -> Authorisation {
  guard needsGrant(method) else { return .allowed }
  guard let client else { return .denied("the client has no valid code signature") }
  if sameSigner && client.signingID != mcpSigningID { return .allowed }
  switch grants[client.key] {
  case .allow: return .allowed
  case .deny: return .denied("\(client.name) is denied in [grants] (\(client.key))")
  case nil: return .ask
  }
}
