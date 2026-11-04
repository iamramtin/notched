// notched: the command-line client of the Notched app.
//
// Exit status: 0 ok, 1 failed, 2 usage, 3 the app is unreachable.
import ArgumentParser
import NotchedCore

struct NotchedCommand: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "notched", abstract: "Screenshots and recordings from the Notched menu bar app.",
    version: Notched.version)
}

NotchedCommand.main()
