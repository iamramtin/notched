// Profile files: reading one, validated, and choosing among a folder of them.
import Foundation

/// The profile in the file at `path`, validated; a file error when it cannot be read, a profile error listing its
/// first problems when it is not a valid profile.
public func loadProfile(atPath path: String) throws -> Profile {
  guard let data = FileManager.default.contents(atPath: path) else {
    throw NotchedError(.file, "cannot read \(path)")
  }
  let report = try validateProfile(bytes: [UInt8](data))
  guard report.ok, let p = report.profile else {
    throw NotchedError(.profile, "\(path) is not a valid profile: " + report.problems.prefix(5).joined(separator: "; "))
  }
  return p
}

/// The valid profiles among the `.json` files in `folder`, in file name order; other files are skipped.
public func validProfiles(in folder: String) -> [Profile] {
  let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
  return names.sorted().filter { $0.hasSuffix(".json") }.compactMap {
    try? loadProfile(atPath: (folder as NSString).appendingPathComponent($0))
  }
}

/// The most trusted of `profiles`, and among equally trusted ones the most recently measured; nil when there are
/// none.
public func mostTrusted(_ profiles: [Profile]) -> Profile? {
  func newest(_ p: Profile) -> String { p.measurements.map(\.date).max() ?? "" }
  return profiles.max { ($0.status, newest($0)) < ($1.status, newest($1)) }
}

/// The most trusted of the `profiles` for the display with `key`, and among equally trusted ones the most recently
/// measured; nil when none is for it.
public func mostTrusted(_ profiles: [Profile], for key: ProfileKey) -> Profile? {
  mostTrusted(profiles.filter { $0.key == key })
}
