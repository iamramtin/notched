// What the window shows: the session, and the few things only the window knows.
import Combine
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

  init(session: FitSession, review: ReviewContext) {
    self.session = session
    self.review = review
  }
}
