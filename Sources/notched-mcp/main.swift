// notched-mcp: the geometry MCP server, over standard input and output. One JSON-RPC message per line in, one
// response per line out; diagnostics go to standard error. It ends when its input does.
//
//   notched-mcp [--profiles DIR]...
//
// Profile directories and the published profiles are searched for profiles by id and for the built-in display's
// profile, the most trusted first. No tool captures the screen, so the server needs no Screen Recording permission.
import Foundation
import NotchedCore
import NotchedTools

var directories: [String] = []
var args = CommandLine.arguments.dropFirst()
while let a = args.popFirst() {
  switch a {
  case "--profiles":
    guard let dir = args.popFirst() else {
      FileHandle.standardError.write(Data("notched-mcp: --profiles needs a directory\n".utf8))
      exit(2)
    }
    directories.append(dir)
  case "--version":
    print(Notched.version)
    exit(0)
  case "--help", "-h":
    print(
      "usage: notched-mcp [--profiles DIR]...\nThe Notched geometry MCP server, over standard input and output.")
    exit(0)
  default:
    FileHandle.standardError.write(Data("notched-mcp: unknown argument \(a)\n".utf8))
    exit(2)
  }
}

var server = MCPServer(profileDirectories: directories)
while let line = readLine(strippingNewline: true) {
  guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
  if let reply = server.handle(Array(line.utf8)) {
    FileHandle.standardOutput.write(Data(reply + [0x0a]))
  }
}
