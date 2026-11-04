// notched-mcp: the capture MCP server, over standard input and output. Each tool is one request to the running
// Notched app over its socket; the app asks the person before a client's first capture and shows a pill for each.
// The server holds no permission of its own. One JSON-RPC message per line in, one response per line out;
// diagnostics go to standard error. It ends when its input does.
import Foundation
import NotchedCore

for a in CommandLine.arguments.dropFirst() {
  switch a {
  case "--version":
    print(Notched.version)
    exit(0)
  case "--help", "-h":
    print(
      "usage: notched-mcp\nThe Notched capture MCP server, over standard input and output. Needs the Notched app running."
    )
    exit(0)
  default:
    FileHandle.standardError.write(Data("notched-mcp: unknown argument \(a)\n".utf8))
    exit(2)
  }
}

var server = CaptureMCPServer { method, params, timeout in callApp(method, params: params, timeout: timeout) }
while let line = readLine(strippingNewline: true) {
  guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
  if let reply = server.handle(Array(line.utf8)) { FileHandle.standardOutput.write(Data(reply)) }
}
