// What the window shows: the session, and the few things only the window knows.
import Combine
import CoreGraphics
import Foundation
import NotchFitCore

@MainActor
final class FitModel: ObservableObject {
  @Published var session: FitSession
  /// An arrow key is down: the HUD gives way to the edge.
  @Published var arrowHeld = false
  /// The blink's phase; always true while the dots do not blink.
  @Published var dotsVisible = true
  let review: ReviewContext
  /// Does what the key does: the buttons call it.
  var perform: (FitKey) -> Void = { _ in }
  /// Where the buttons are drawn, in the window's content space from its top left.
  var buttonFrames: [CGRect] = []

  init(session: FitSession, review: ReviewContext) {
    self.session = session
    self.review = review
  }
}
