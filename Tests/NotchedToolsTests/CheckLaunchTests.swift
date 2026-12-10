import Foundation
import NotchedCore
import Testing

@testable import NotchedTools

@Suite struct CheckLaunchTests {
  private let program = "/Users/someone/notched/.build/release/notched"

  @Test func theAppIsLookedForBesideTheProgramThenInTheApplicationFoldersThenInTheClonesBuildFolder() {
    let paths = CheckLauncher.searchPaths(
      program: program, home: "/Users/someone", workingDirectory: "/Users/someone/work")
    #expect(
      paths == [
        "/Users/someone/notched/.build/release/NotchFit.app",
        "/Users/someone/notched/apps/NotchFit/build/NotchFit.app", "/Applications/NotchFit.app",
        "/Users/someone/Applications/NotchFit.app", "/Users/someone/work/apps/NotchFit/build/NotchFit.app",
      ])
  }

  @Test func aFolderNamedTwiceIsLookedInOnce() {
    let paths = CheckLauncher.searchPaths(
      program: program, home: "/Users/someone", workingDirectory: "/Users/someone/notched")
    #expect(paths.count == Set(paths).count && paths.count == 4)
    #expect(CheckLauncher.searchPaths(program: nil, home: "/h", workingDirectory: "/w").count == 3)
  }

  @Test func theFirstPlaceThatHoldsTheAppWins() throws {
    let paths = ["/a/NotchFit.app", "/b/NotchFit.app", "/c/NotchFit.app"]
    #expect(try CheckLauncher.findApp(in: paths, exists: { $0 != "/a/NotchFit.app" }) == "/b/NotchFit.app")
  }

  @Test func noAppIsAFileErrorThatListsThePlacesAndGivesTheBuildCommand() {
    let paths = ["/a/NotchFit.app", "/b/NotchFit.app"]
    do {
      _ = try CheckLauncher.findApp(in: paths, exists: { _ in false })
      Issue.record("an app that does not exist was found")
    } catch let e as NotchedError {
      #expect(e.code == .file && e.exitStatus == 1)
      #expect(e.message.contains("NotchFit.app not found") && e.message.contains("/a/NotchFit.app, /b/NotchFit.app"))
      #expect(e.message.contains("sh scripts/build-app.sh") && e.message.contains("NOTCHED_SIGN_IDENTITY"))
    } catch {
      Issue.record("\(error)")
    }
  }

  @Test func withNoOptionsTheCommandOpensTheAppInCheckMode() throws {
    let launch = try CheckLauncher.launch(app: "/Applications/NotchFit.app", request: CheckRequest())
    #expect(launch.executable == "/usr/bin/open")
    #expect(launch.arguments == ["-n", "-a", "/Applications/NotchFit.app", "--args", "--check"])
    #expect(launch.text == "/usr/bin/open -n -a /Applications/NotchFit.app --args --check")
  }

  @Test func everyOptionIsPassedThrough() throws {
    let request = CheckRequest(profile: "/p/x.json", profiles: "/p", checks: "/c", style: "glow")
    let launch = try CheckLauncher.launch(app: "/A/NotchFit.app", request: request)
    #expect(
      launch.arguments == [
        "-n", "-a", "/A/NotchFit.app", "--args", "--check", "--profile", "/p/x.json", "--profiles", "/p", "--checks",
        "/c",
        "--style", "glow",
      ])
  }

  @Test func aStyleThatIsNeitherCrispNorGlowIsAUsageError() {
    for style in ["soft", "Crisp", ""] {
      do {
        _ = try CheckLauncher.launch(app: "/A", request: CheckRequest(style: style))
        Issue.record("\(style) was accepted")
      } catch let e as NotchedError {
        #expect(e.code == .usage && e.exitStatus == 2 && e.message.contains("crisp or glow"))
      } catch {
        Issue.record("\(error)")
      }
    }
    #expect(throws: Never.self) { try CheckLauncher.checkStyle("crisp") }
    #expect(throws: Never.self) { try CheckLauncher.checkStyle(nil) }
  }

  @Test func pathsBecomeAbsoluteAndAnIdStaysAsTyped() {
    let existing: Set<String> = ["/work/mine.json"]
    let request = CheckRequest(profile: "mine.json", profiles: "seeds/../seeds", checks: "~/checks")
    let resolved = CheckLauncher.resolved(request, workingDirectory: "/work", exists: { existing.contains($0) })
    #expect(resolved.profile == "/work/mine.json")
    #expect(resolved.profiles == "/work/seeds")
    #expect(resolved.checks == (NSHomeDirectory() as NSString).appendingPathComponent("checks"))
    let id = CheckLauncher.resolved(
      CheckRequest(profile: "Mac17,2-3024x1964-hand-fit-2026-11-07"), workingDirectory: "/work", exists: { _ in false })
    #expect(id.profile == "Mac17,2-3024x1964-hand-fit-2026-11-07", "an id is not a path")
    #expect(CheckLauncher.resolved(CheckRequest(), workingDirectory: "/work", exists: { _ in true }) == CheckRequest())
  }
}
