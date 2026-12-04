import Foundation
import NotchedCore
import Testing

@testable import NotchedMeasure

@Suite struct TargetViewerTests {
  private let names = ["edge.png", "dark.png", "phase-0-0.png"]

  @Test func arrowsMoveThroughTheFramesAndStopAtTheEnds() {
    var state = TargetViewerState(names: names)
    #expect(state.index == 0)
    #expect(state.handle(.left) == .none && state.index == 0)
    #expect(state.handle(.right) == .show(1))
    #expect(state.handle(.right) == .show(2))
    #expect(state.handle(.right) == .none && state.index == 2)
    #expect(state.handle(.left) == .show(1) && state.index == 1)
  }

  @Test func hintStartsHiddenAndHTogglesIt() {
    var state = TargetViewerState(names: names)
    #expect(!state.hintVisible)  // hidden on open: no lit glyphs in the first frame photographed
    #expect(state.handle(.character("h")) == .hint(true) && state.hintVisible)
    #expect(state.handle(.character("h")) == .hint(false) && !state.hintVisible)
    // moving on keeps the choice
    _ = state.handle(.character("h"))
    #expect(state.handle(.right) == .show(1) && state.hintVisible)
  }

  @Test func escapeClosesAndOtherKeysDoNothing() {
    var state = TargetViewerState(names: names)
    #expect(state.handle(.escape) == .close)
    for key in [RunnerKey.up, .down, .space, .enter, .character("x")] { #expect(state.handle(key) == .none) }
    #expect(state.index == 0)
  }

  @Test func theHintNamesTheFrameAndItsPlace() {
    var state = TargetViewerState(names: names)
    _ = state.handle(.right)
    #expect(state.hint.hasPrefix("dark.png  (2 of 3)"), "\(state.hint)")
  }

  @Test func aSessionForAnotherDisplayIsRefused() {
    let display = ProfileKey(
      modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1, displayProduct: 2)
    var other = display
    #expect(TargetViewerState.problem(session: display, display: display) == nil)
    other.modelIdentifier = "Test2,2"
    #expect(TargetViewerState.problem(session: other, display: display)?.contains("Test2,2") == true)
    other = display
    other.panelWidth = 3456
    #expect(TargetViewerState.problem(session: other, display: display)?.contains("3456×1964") == true)
  }
}
