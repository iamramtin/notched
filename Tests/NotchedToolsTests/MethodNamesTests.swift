import NotchedCore
import NotchedTools
import Testing

/// `show` lists each observer method once, however many tool versions measured it.
@Suite struct MethodNamesTests {
  func measurement(_ method: MeasurementMethod, _ version: String) -> NotchedCore.Measurement {
    NotchedCore.Measurement(method: method, version: version, date: "2026-11-03", contributor: "test")
  }

  @Test func eachObserverMethodIsListedOnce() {
    let names = Operations.methodNames([
      measurement(.observerVernier, "0.3.0"), measurement(.observerMatching, "0.3.0"),
      measurement(.observerVernier, "0.4.0"), measurement(.observerMatching, "0.4.0"),
    ])
    #expect(names == ["observer-vernier", "observer-matching"])
  }

  @Test func otherMethodsKeepOneEntryPerMeasurement() {
    let names = Operations.methodNames([
      measurement(.edgeIntegration, "0.4.0"), measurement(.edgeIntegration, "0.4.0"), measurement(.photometry, "0.4.0"),
    ])
    #expect(names == ["edge-integration", "edge-integration", "photometry"])
  }
}
