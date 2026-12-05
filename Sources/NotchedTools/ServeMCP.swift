// The MCP server's loop, shared by `notched mcp` and `notched-mcp`.
import Foundation

/// Serves MCP over standard input and output until the input ends: one JSON-RPC message per line in, one response per
/// line out.
public func serveMCP(profileDirectories: [String]) {
  var server = MCPServer(profileDirectories: profileDirectories)
  while let line = readLine(strippingNewline: true) {
    guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
    if let reply = server.handle(Array(line.utf8)) {
      FileHandle.standardOutput.write(Data(reply + [0x0a]))
    }
  }
}
