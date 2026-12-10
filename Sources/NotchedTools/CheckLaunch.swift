// `notched check`: finds NotchFit.app and builds the command that opens it in check mode. Pure: the search is given the
// places and a way to ask whether a folder exists, so a test launches nothing and needs no app.
import Foundation
import NotchedCore

/// The command that opens NotchFit in check mode.
public struct CheckLaunch: Equatable, Sendable {
  /// `/usr/bin/open`.
  public let executable: String
  /// `-n -a APP --args --check ...`: a new copy of the app is opened by path, so a NotchFit that is already running
  /// still gets the arguments, and the rest is the app's own arguments.
  public let arguments: [String]

  /// The command as typed, for an error or a dry run.
  public var text: String { ([executable] + arguments).joined(separator: " ") }
}

/// What `notched check` passes through to the app. Paths are absolute, so the app, started from another folder, reads
/// the same files.
public struct CheckRequest: Equatable, Sendable {
  /// A profile file or id; nil for the most trusted profile of the built-in display.
  public var profile: String?
  /// A folder of profiles to choose from.
  public var profiles: String?
  /// The folder a record is saved in.
  public var checks: String?
  /// `crisp` or `glow`; nil for the app's default, crisp.
  public var style: String?

  public init(profile: String? = nil, profiles: String? = nil, checks: String? = nil, style: String? = nil) {
    self.profile = profile
    self.profiles = profiles
    self.checks = checks
    self.style = style
  }
}

public enum CheckLauncher {
  /// The app's name, and the command that builds it.
  public static let appName = "NotchFit.app"
  public static let buildCommand =
    "(cd apps/NotchFit && NOTCHED_SIGN_IDENTITY=\"Notched Development\" sh scripts/build-app.sh)"

  /// The places NotchFit.app is looked for, in order: beside the `notched` program, in `/Applications`, in the home
  /// folder's `Applications`, and in the build folder of the clone the program was built in (`.build/release/notched` is
  /// two folders below the clone) and of the folder the command is run from.
  /// - Parameters:
  ///   - program: the real path of the `notched` program, links followed; nil when unknown.
  ///   - home: the home folder.
  ///   - workingDirectory: the folder the command is run from.
  public static func searchPaths(program: String?, home: String, workingDirectory: String) -> [String] {
    var paths: [String] = []
    if let program {
      let folder = (program as NSString).deletingLastPathComponent
      paths.append((folder as NSString).appendingPathComponent(appName))
      // .build/release/notched: the clone is two folders above the folder of the program
      let clone = ((folder as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent
      paths.append((clone as NSString).appendingPathComponent("apps/NotchFit/build/\(appName)"))
    }
    paths.append("/Applications/\(appName)")
    paths.append((home as NSString).appendingPathComponent("Applications/\(appName)"))
    paths.append((workingDirectory as NSString).appendingPathComponent("apps/NotchFit/build/\(appName)"))
    var seen = Set<String>()
    return paths.filter { seen.insert($0).inserted }
  }

  /// The first of `paths` that `exists`.
  /// - Throws: a `file` error that lists the places looked in and gives the build command.
  public static func findApp(in paths: [String], exists: (String) -> Bool) throws -> String {
    guard let found = paths.first(where: exists) else {
      throw NotchedError(
        .file,
        "\(appName) not found (looked in \(paths.joined(separator: ", "))); build it first: \(buildCommand)")
    }
    return found
  }

  /// `path` made absolute against `workingDirectory`, with `~` expanded and `.` and `..` folded.
  public static func absolutePath(_ path: String, workingDirectory: String) -> String {
    let expanded = (path as NSString).expandingTildeInPath
    let full = expanded.hasPrefix("/") ? expanded : (workingDirectory as NSString).appendingPathComponent(expanded)
    return (full as NSString).standardizingPath
  }

  /// `request` with its paths absolute, as the app, started from another folder, needs them. A `profile` that names no
  /// existing file is an id and stays as typed.
  public static func resolved(_ request: CheckRequest, workingDirectory: String, exists: (String) -> Bool)
    -> CheckRequest
  {
    func absolute(_ path: String) -> String { absolutePath(path, workingDirectory: workingDirectory) }
    var out = request
    if let profile = request.profile, exists(absolute(profile)) { out.profile = absolute(profile) }
    out.profiles = request.profiles.map(absolute)
    out.checks = request.checks.map(absolute)
    return out
  }

  /// Refuses a style that is neither `crisp` nor `glow`.
  /// - Throws: a `usage` error naming the style.
  public static func checkStyle(_ style: String?) throws {
    if let style, EdgeStyleName(rawValue: style) == nil {
      throw NotchedError(.usage, "--style is \(style); use crisp or glow")
    }
  }

  /// The command that opens `app` in check mode with the options of `request`, whose paths are already absolute.
  /// - Throws: a `usage` error when the style is neither `crisp` nor `glow`.
  public static func launch(app: String, request: CheckRequest) throws -> CheckLaunch {
    try checkStyle(request.style)
    var args = ["-n", "-a", app, "--args", "--check"]
    if let profile = request.profile { args += ["--profile", profile] }
    if let profiles = request.profiles { args += ["--profiles", profiles] }
    if let checks = request.checks { args += ["--checks", checks] }
    if let style = request.style { args += ["--style", style] }
    return CheckLaunch(executable: "/usr/bin/open", arguments: args)
  }

  private enum EdgeStyleName: String { case crisp, glow }
}
