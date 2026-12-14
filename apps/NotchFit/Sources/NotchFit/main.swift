// NotchFit: a hand fit of this Mac's notch, set pixel by pixel in a window over it, saved as a seed for Notched
// Measure.
//
//   NotchFit [--handle NAME] [--seeds DIR]
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

app.mainMenu = makeMainMenu()
let controller = AppController(arguments: Array(CommandLine.arguments.dropFirst()))
controller.start()
app.run()
