// notchatlas-mcp: the geometry MCP server, over standard input and output. One JSON-RPC message per line in, one
// response per line out; diagnostics go to standard error. It ends when its input does.
//
//   notchatlas-mcp [--profiles DIR]...
//
// Profile directories are searched for profiles by id and for the built-in display's profile. No tool captures the
// screen, so the server needs no Screen Recording permission.
import Foundation
import NotchAtlasCore
import NotchAtlasTools

var directories: [String] = []
var args = CommandLine.arguments.dropFirst()
while let a = args.popFirst() {
  switch a {
  case "--profiles":
    guard let dir = args.popFirst() else {
      FileHandle.standardError.write(Data("notchatlas-mcp: --profiles needs a directory\n".utf8))
      exit(2)
    }
    directories.append(dir)
  case "--version":
    print(NotchAtlas.version)
    exit(0)
  case "--help", "-h":
    print(
      "usage: notchatlas-mcp [--profiles DIR]...\nThe NotchAtlas geometry MCP server, over standard input and output.")
    exit(0)
  default:
    FileHandle.standardError.write(Data("notchatlas-mcp: unknown argument \(a)\n".utf8))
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
