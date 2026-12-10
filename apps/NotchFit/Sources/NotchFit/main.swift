// NotchFit: a hand fit of this Mac's notch and the panel's corners, set pixel by pixel, saved as a seed for Notched
// Measure; and, with --check, the edge check of a profile over the whole screen.
//
//   NotchFit [--handle NAME] [--seeds DIR]
//   NotchFit --check [--profile ID|FILE] [--profiles DIR] [--checks DIR] [--style crisp|glow] [--handle NAME] [--seeds DIR]
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let controller = AppController(arguments: Array(CommandLine.arguments.dropFirst()))
controller.start()
app.run()
