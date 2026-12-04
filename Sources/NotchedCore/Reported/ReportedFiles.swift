// Record files: reading one, validated, and reading a folder of them.
import Foundation

/// The record in the file at `path`, validated; a `file` error listing its problems when it cannot be read or is not a
/// valid record.
public func loadReportedGeometry(atPath path: String) throws -> ReportedGeometry {
  guard let data = FileManager.default.contents(atPath: path) else {
    throw NotchedError(.file, "cannot read \(path)")
  }
  let report = validateReportedGeometry(bytes: [UInt8](data))
  guard report.ok, let record = report.record else {
    throw NotchedError(
      .file,
      "\(path) is not a valid \(ReportedGeometry.schemaName) record:\n"
        + report.problems.map { "  \($0)" }.joined(separator: "\n"))
  }
  return record
}

/// The records among the `.json` files in `folder`, in file name order; other files are skipped. A `.json` file that is
/// not a valid record is an error, so a count built from the folder never silently drops one.
/// - Throws: `file` when the folder cannot be read, or naming the file and its problems when one is not valid.
public func validRecords(strictlyIn folder: String) throws -> [ReportedGeometry] {
  try jsonFileNames(in: folder).map {
    try loadReportedGeometry(atPath: (folder as NSString).appendingPathComponent($0))
  }
}
