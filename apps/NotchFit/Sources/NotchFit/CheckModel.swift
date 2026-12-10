// What the check window shows: the line, the marks so far, and how the check ended.
import Combine
import Foundation
import NotchFitCore
import NotchedCore

/// How a check ended, once a record is asked for.
enum CheckResult: Equatable {
  /// The record is saved at `path`, shown with the home folder as `~`.
  case saved(path: String)
  /// Nothing was written; `reason` says why.
  case failed(reason: String)
}

@MainActor
final class CheckModel: ObservableObject {
  @Published var marking: CheckMarking
  @Published var result: CheckResult?
  let profile: Profile
  let image: EdgeLineImage
  let style: EdgeLineStyle
  /// The display, mode, and OS build, on one line.
  let displayLine: String
  /// The folder a record is saved in, as shown.
  let checksPath: String
  let labels: [UnmeasuredCornerLabel]

  init(profile: Profile, image: EdgeLineImage, displayLine: String, checksPath: String) {
    self.profile = profile
    self.image = image
    style = image.style
    self.displayLine = displayLine
    self.checksPath = checksPath
    marking = CheckMarking(segments: checkSegments(of: image), judgeable: image.forJudging)
    labels = unmeasuredCornerLabels(of: image)
  }

  /// The profile's id, status, and digest: what the line is of.
  var header: String { edgeLineHeader(profile) }
}
