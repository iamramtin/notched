// What no output of a reported-geometry command may contain: the names of this host and user, the home directory and
// other paths, and (macOS, read here by the test through IOKit) the machine's serial number and platform UUID and the
// display's serial number. Test support only: the library never reads these.
import Foundation

#if os(macOS)
  import CoreGraphics
  import IOKit
#endif

/// The private values of this machine and session worth looking for, and the path fragments that mark a path.
public func privateValues() -> [String] {
  var values: [String] = ["/Users/", "/private/", "/var/", "/tmp", "~/", NSHomeDirectory()]
  for name in [ProcessInfo.processInfo.hostName, NSUserName(), NSFullUserName()] where name.count >= 3 {
    values.append(name)
  }
  #if os(macOS)
    if let local = Host.current().localizedName, local.count >= 3 { values.append(local) }
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
    if service != 0 {
      for property in ["IOPlatformSerialNumber", "IOPlatformUUID"] {
        if let v = IORegistryEntryCreateCFProperty(service, property as CFString, kCFAllocatorDefault, 0)?
          .takeRetainedValue() as? String, !v.isEmpty
        {
          values.append(v)
        }
      }
      IOObjectRelease(service)
    }
    var ids = [CGDirectDisplayID](repeating: 0, count: 32)
    var count: UInt32 = 0
    if CGGetActiveDisplayList(32, &ids, &count) == .success {
      for id in ids.prefix(Int(count)) {
        let serial = String(CGDisplaySerialNumber(id))
        if serial.count >= 6 { values.append(serial) }
      }
    }
  #endif
  return values
}

/// The private values that `text` contains, plus any of `extra` (such as a file path the command was given).
public func privateFieldsFound(in text: String, extra: [String] = []) -> [String] {
  (privateValues() + extra).filter { !$0.isEmpty && text.contains($0) }
}
