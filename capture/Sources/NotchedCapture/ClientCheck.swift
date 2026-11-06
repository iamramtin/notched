// Code signatures of the app's clients: who is on the other end of the socket, by its audit token, checked as valid
// on disk and in memory.
import Foundation
import NotchAtlasCore
import NotchedCore
import Security

/// The identity of the process with this audit token, if its code signature is valid.
public func clientIdentity(auditToken: [UInt8]) -> ClientIdentity? {
  var code: SecCode?
  let attributes = [kSecGuestAttributeAudit: Data(auditToken) as CFData] as CFDictionary
  guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess, let code,
    SecCodeCheckValidity(code, [], nil) == errSecSuccess
  else { return nil }
  return identity(of: code)
}

/// This process's own identity.
public func ownIdentity() -> ClientIdentity? {
  var code: SecCode?
  guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
  return identity(of: code)
}

/// Whether two identities are signed with the same certificate. Ad hoc signatures never match.
public func sameSigner(_ a: ClientIdentity?, _ b: ClientIdentity?) -> Bool {
  guard let ca = a?.certificate, let cb = b?.certificate else { return false }
  return ca == cb
}

private func identity(of code: SecCode) -> ClientIdentity? {
  var staticCode: SecStaticCode?
  guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
  var info: CFDictionary?
  guard
    SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
      == errSecSuccess,
    let d = info as? [String: Any], let id = d[kSecCodeInfoIdentifier as String] as? String
  else { return nil }
  let leaf = (d[kSecCodeInfoCertificates as String] as? [SecCertificate])?.first
  let certificate = leaf.map { SHA256.hash([UInt8](SecCertificateCopyData($0) as Data)).hex }
  let signer = leaf.flatMap { SecCertificateCopySubjectSummary($0) as String? }
  let cdhash = (d[kSecCodeInfoUnique as String] as? Data).map { $0.map { String(format: "%02x", $0) }.joined() }
  let executable = (d[kSecCodeInfoMainExecutable as String] as? URL)?.path
  return ClientIdentity(
    signingID: id, certificate: certificate, cdhash: cdhash, executable: executable, signer: signer)
}
