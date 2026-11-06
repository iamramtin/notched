// Ported from Shot's unit checks (shot/test/main.swift, regions, whole points, points and pixels, H.264 sizes,
// names, shortcuts), every assertion kept; names follow Mimeo's template.
import Foundation
import MimeoCore
import NotchedCore
import Testing

func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> PixelRect { PixelRect(x: x, y: y, width: w, height: h) }

@Test func linksNotched() {
  #expect(Mimeo.notchedVersion == Notched.version)
}

@Suite struct RegionTests {
  @Test func sixRegionsAndTheirNames() {
    #expect(Region.allCases.count == 6)
    for (name, want) in [
      ("full", Region.full), ("fullscreen", .full), ("Full-Screen", .full), ("top-half", .topHalf),
      ("TopHalf", .topHalf), ("top_half", .topHalf), ("top half", .topHalf), ("bottom-half", .bottomHalf),
      ("left-half", .leftHalf), ("right-half", .rightHalf), ("Top-Quarter", .topQuarter),
    ] {
      #expect(Region(name: name) == want, "\(name)")
    }
    #expect(Region(name: "middle") == nil && Region(name: "") == nil)
  }

  @Test func regionsOfA14InchPanelAndAnOddOne() {
    for (region, want) in [
      (Region.full, rect(0, 0, 3024, 1964)), (.topHalf, rect(0, 0, 3024, 982)), (.bottomHalf, rect(0, 982, 3024, 982)),
      (.leftHalf, rect(0, 0, 1512, 1964)), (.rightHalf, rect(1512, 0, 1512, 1964)),
      (.topQuarter, rect(0, 0, 3024, 491)),
    ] {
      #expect(pixelRect(region, width: 3024, height: 1964) == want, "\(region)")
    }
    for (region, want) in [
      (Region.topHalf, rect(0, 0, 3455, 1116)), (.bottomHalf, rect(0, 1116, 3455, 1117)),
      (.leftHalf, rect(0, 0, 1727, 2233)), (.rightHalf, rect(1727, 0, 1728, 2233)),
      (.topQuarter, rect(0, 0, 3455, 558)),
    ] {
      #expect(pixelRect(region, width: 3455, height: 2233) == want, "\(region)")
    }
  }

  @Test func halvesTileTheirDisplayExactly() {
    for w in [1, 2, 3, 1023, 2234, 3455, 5120, 6016] {
      for h in [1, 2, 3, 1117, 1964, 2233, 3384] {
        let t = pixelRect(.topHalf, width: w, height: h)
        let b = pixelRect(.bottomHalf, width: w, height: h)
        let l = pixelRect(.leftHalf, width: w, height: h)
        let r = pixelRect(.rightHalf, width: w, height: h)
        let q = pixelRect(.topQuarter, width: w, height: h)
        #expect(t.height + b.height == h && b.y == t.height && l.width + r.width == w && r.x == l.width, "\(w)×\(h)")
        #expect(q.height <= t.height && q.y == 0 && r.x + r.width == w && b.y + b.height == h, "\(w)×\(h)")
      }
    }
  }

  @Test func regionsOnWholePoints() {
    for (region, want) in [
      (Region.full, rect(0, 0, 3024, 1964)), (.topHalf, rect(0, 0, 3024, 982)), (.bottomHalf, rect(0, 982, 3024, 982)),
      (.leftHalf, rect(0, 0, 1512, 1964)), (.rightHalf, rect(1512, 0, 1512, 1964)),
      (.topQuarter, rect(0, 0, 3024, 490)),
    ] {
      #expect(regionRect(region, pointWidth: 1512, pointHeight: 982, scale: 2) == want, "\(region)")
    }
    #expect(regionRect(.topHalf, pointWidth: 1728, pointHeight: 1117, scale: 2) == rect(0, 0, 3456, 1116))
    #expect(regionRect(.bottomHalf, pointWidth: 1728, pointHeight: 1117, scale: 2) == rect(0, 1116, 3456, 1118))
    #expect(regionRect(.topQuarter, pointWidth: 1728, pointHeight: 1117, scale: 2) == rect(0, 0, 3456, 558))
    for (pw, ph) in [(1512, 982), (1728, 1117), (1800, 1169), (1147, 745), (2560, 1440)] {
      for region in Region.allCases {
        let r = regionRect(region, pointWidth: pw, pointHeight: ph, scale: 2)
        #expect(r.x % 2 == 0 && r.y % 2 == 0 && r.width % 2 == 0 && r.height % 2 == 0, "\(region) \(pw)×\(ph)")
        #expect(recordingSize(for: r, scale: 2).source == r)
      }
    }
    #expect(recordingSize(for: rect(0, 0, 1513, 983), scale: 1).source == rect(0, 0, 1512, 982))
    #expect(recordingSize(for: rect(0, 0, 1513, 982), scale: 2).source.width == 1512)
  }

  @Test func drawnRegionsSnapOutwardToWholePoints() {
    let r = snappedRect(Rect(x: 10.4, y: 20.6, width: 99.2, height: 49.9), pointWidth: 1512, pointHeight: 982, scale: 2)
    #expect(r == rect(20, 40, 200, 102))
    #expect(
      snappedRect(Rect(x: -50, y: -50, width: 60, height: 60), pointWidth: 1512, pointHeight: 982, scale: 2)
        == rect(0, 0, 20, 20))
    #expect(
      snappedRect(Rect(x: 2000, y: 0, width: 10, height: 10), pointWidth: 1512, pointHeight: 982, scale: 2) == nil)
  }

  @Test func pointsAndPixels() {
    for (pw, ph, scale, ww, wh) in [
      (1512.0, 982.0, 2.0, 3024, 1964), (1728, 1117, 2, 3456, 2234), (1800, 1169, 2, 3600, 2338),
      (1920, 1080, 1, 1920, 1080),
      (1280, 720, 1.5, 1920, 1080),
    ] {
      let px = displayPixels(pointWidth: pw, pointHeight: ph, scale: scale)
      #expect(px.width == ww && px.height == wh)
    }
    #expect(pointRect(rect(1727, 0, 1728, 2233), scale: 2) == Rect(x: 863.5, y: 0, width: 864, height: 1116.5))
    #expect(pointRect(rect(10, 20, 30, 40), scale: 1) == Rect(x: 10, y: 20, width: 30, height: 40))
  }

  @Test func h264AndHEVCFrameSizes() {
    #expect(
      recordingSize(for: rect(0, 0, 3024, 1964))
        == RecordingSize(source: rect(0, 0, 3024, 1964), width: 3024, height: 1964, scaled: false))
    #expect(
      recordingSize(for: rect(0, 0, 1727, 2233))
        == RecordingSize(source: rect(0, 0, 1726, 2232), width: 1726, height: 2232, scaled: false))
    #expect(recordingSize(for: rect(0, 0, 3456, 2234)).scaled == false)
    for (w, h) in [(5120, 2880), (6016, 3384), (7680, 4320)] {
      let s = recordingSize(for: rect(0, 0, w, h))
      let aspect = abs(Double(s.width) / Double(s.height) - Double(w) / Double(h)) < 0.01
      #expect(s.scaled && macroblocks(s.width, s.height) <= Codec.h264.maxMacroblocks && s.width % 2 == 0)
      #expect(s.height % 2 == 0 && aspect && s.source == rect(0, 0, w, h), "\(w)×\(h)")
      // HEVC's level takes 5K and 6K whole
      #expect(recordingSize(for: rect(0, 0, w, h), codec: .hevc).scaled == (w * h > 35_651_584), "\(w)×\(h) HEVC")
    }
    #expect(recordingSize(for: rect(0, 0, 5120, 2880)).width == 4096)
  }
}

@Suite struct NamingTests {
  let utc = TimeZone(identifier: "UTC")!
  // 2026-11-01 15:45:09 UTC
  let when = Date(timeIntervalSince1970: 1_793_547_909)

  @Test func templateFillsItsFields() throws {
    let (d, t) = dateAndTime(when, timeZone: utc)
    #expect(d == "2026-11-01" && t == "15.45.09")
    // the names macOS gives its own screenshots and recordings
    #expect(
      NameTemplate.screenshots.name(date: when, timeZone: utc, kind: "screenshot", display: "built-in", region: "full")
        == "Screenshot 2026-11-01 at 15.45.09")
    #expect(
      NameTemplate.recordings.name(date: when, timeZone: utc, kind: "recording", display: "built-in", region: "full")
        == "Screen Recording 2026-11-01 at 15.45.09")
    let custom = try NameTemplate("{kind} {region} on {display} {date}")
    #expect(
      custom.name(date: when, timeZone: utc, kind: "recording", display: "LG/27:1", region: "top-half")
        == "recording top-half on LG-27-1 2026-11-01")
  }

  @Test(arguments: ["", "a/{date}", "{date", "{when}", "x}", "a:b"])
  func badTemplatesAreRefused(_ t: String) {
    #expect(throws: NotchedError.self) { try NameTemplate(t) }
  }

  /// A taken name is numbered as macOS numbers it, " (2)" and on, and a companion taken counts as the name taken.
  @Test func aTakenNameGetsASuffixCompanionsIncluded() {
    let dir = URL(fileURLWithPath: "/tmp/shots", isDirectory: true)
    let name = "Screenshot 2026-11-01 at 15.45.09"
    let first = availableURL(in: dir, name: name, ext: "png") { _ in false }
    #expect(first.path == "/tmp/shots/Screenshot 2026-11-01 at 15.45.09.png")
    let taken: Set<String> = ["\(name).png", "\(name) (2).notch.png"]
    let third = availableURL(in: dir, name: name, ext: "png", companions: ["notch.png"]) {
      taken.contains($0.lastPathComponent)
    }
    #expect(third.lastPathComponent == "Screenshot 2026-11-01 at 15.45.09 (3).png")
  }
}

@Suite struct KeyTests {
  @Test func shortcutsParseAndLabel() throws {
    let c = try #require(parseKeyCombo("cmd+shift+d"))
    #expect(c.keyCode == 0x02 && c.modifiers == Modifier.command | Modifier.shift && keyLabel(c) == "⇧⌘D")
    let h = try #require(parseKeyCombo("hyper+r"))
    #expect(h.keyCode == 0x0F && h.modifiers == Modifier.hyper && keyLabel(h) == "Hyper+R")
    let s = try #require(parseKeyCombo(" Ctrl + Opt + Cmd + R "))
    #expect(s.modifiers == Modifier.control | Modifier.option | Modifier.command && keyLabel(s) == "⌃⌥⌘R")
    #expect(parseKeyCombo("cmd+f5")?.keyCode == 0x60)
    for bad in ["d", "cmd+shift", "cmd+d+e", "cmd+foo", ""] { #expect(parseKeyCombo(bad) == nil, "\(bad)") }
    #expect(keyLabel(try #require(parseKeyCombo("ctrl+shift+cmd+4"))) == "⌃⇧⌘4")
  }
}
