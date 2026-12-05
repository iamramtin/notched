// What `notched report --contribute` prepares: the pre-filled form address and the notice of what a record holds.
import Foundation
import NotchedCore

extension Operations {
  /// The page that opens a record contribution with the record and the version already filled in: the repository's
  /// "Submit a reported record" issue form. Opening it posts nothing; the person reviews and submits it.
  public static func contributionURL(record: ReportedGeometry, version: String) throws -> String {
    let text = String(decoding: try record.fileBytes(), as: UTF8.self)
    let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    func q(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: unreserved) ?? s }
    return
      "https://github.com/iamramtin/notched/issues/new?template=submit-record.yml&record=\(q(text))&version=\(q(version))"
  }

  /// What a contributed record holds, in one paragraph, so the person knows before it is sent.
  public static func contributionNotice(record: ReportedGeometry) -> String {
    let k = record.key
    return
      "The record holds the model (\(k.modelIdentifier)), the panel (\(k.panelWidth)×\(k.panelHeight)), the display's vendor and product ids, the macOS version and build (\(record.os.version), \(record.os.build)), the current display mode, and the cut-out rectangle macOS reports. It holds no serial number, host name, user name, path, or date. This tool posts nothing: the page it opens is a form to review and submit."
  }
}
