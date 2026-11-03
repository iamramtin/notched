// notchatlas: reads, validates, reduces, and exports display cut-out profiles. Needs no Screen Recording permission.
//
// Exit status: 0 ok, 1 failed, 2 usage.
import Foundation
import NotchAtlasCore

// TODO: identify, show, validate, reduce, export.
let usage = "usage: notchatlas --version\n"

/// The exit status and output for `arguments` (without the program name).
func run(_ arguments: [String]) -> (status: Int32, output: String) {
  switch arguments {
  case ["--version"]: return (0, NotchAtlas.version + "\n")
  case ["-h"], ["--help"]: return (0, usage)
  default: return (2, usage)
  }
}

let result = run(Array(CommandLine.arguments.dropFirst()))
FileHandle(fileDescriptor: result.status == 0 ? 1 : 2).write(Data(result.output.utf8))
exit(result.status)
