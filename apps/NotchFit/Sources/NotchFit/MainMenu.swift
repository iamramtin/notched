// The app's one menu: ⌘Q and Quit end the app in every stage. Nothing is saved on the way out: a seed or hole file is
// written only by Return in Review, so quitting never loses or replaces a saved one.
import AppKit

@MainActor
func makeMainMenu() -> NSMenu {
  let main = NSMenu()
  let appItem = NSMenuItem()
  main.addItem(appItem)
  let menu = NSMenu()
  menu.addItem(withTitle: "Quit NotchFit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
  appItem.submenu = menu
  return main
}
