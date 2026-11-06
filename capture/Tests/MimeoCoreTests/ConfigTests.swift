// The settings layers; Shot's settings checks (shot/test/main.swift, settings) carried over where Mimeo keeps the
// behaviour.
import Foundation
import MimeoCore
import NotchedCore
import Testing

func file(_ text: String) throws -> TOMLValue { try TOMLDocument(text).root }

@Suite struct ConfigTests {
  @Test func defaults() {
    let s = Settings.standard
    #expect(s.captureDelay == 0 && s.delayedCaptureDelay == 3 && s.display == "main" && s.preset == .full)
    #expect(
      s.clipboard && s.save && s.folder == "" && s.screenshotTemplate == .screenshots
        && s.recordingTemplate == .recordings && !s.openAfter)
    #expect(s.fps == 60 && s.codec == .h264 && s.recordingCursor && !s.captureCursor && s.recordingLimit == 0)
    #expect(s.notchCopy && s.sound && s.hud && s.outline && !s.banner && s.holdSeconds == 0.4)
    #expect(s.bindings.count == 7)
    #expect(s.bindings.last == HotkeyBinding(keys: "hyper+r", tap: .screenshot, hold: .record))
  }

  @Test func theDefaultFileIsTheDefaults() throws {
    let r = resolveSettings(file: try file(defaultConfigText()))
    #expect(r.warnings.isEmpty, "\(r.warnings)")
    #expect(r.settings == Settings.standard)
  }

  @Test func layersApplyInOrder() throws {
    let f = try file(
      """
      [recording]
      fps = 50
      codec = "hevc"
      [display.builtin.recording]
      fps = 40
      [display."Mac17,2-3024x1964".capture]
      preset = "Top Half"
      """)
    let base = resolveSettings(file: f)
    #expect(base.settings.fps == 50 && base.settings.codec == .hevc && base.warnings.isEmpty)
    let display = resolveSettings(file: f, displaySections: ["builtin", "Mac17,2-3024x1964"])
    #expect(display.settings.fps == 40 && display.settings.preset == .topHalf)
    let env = resolveSettings(
      file: f, displaySections: ["builtin"],
      environment: ["MIMEO_RECORDING_FPS": "30", "MIMEO_OUTPUT_FOLDER": "~/x"])
    #expect(env.settings.fps == 30 && env.settings.folder == "~/x")
    let flags = resolveSettings(
      file: f, displaySections: ["builtin"], environment: ["MIMEO_RECORDING_FPS": "30"],
      flags: ["recording.fps": "24", "output.clipboard": "false"])
    #expect(flags.settings.fps == 24 && !flags.settings.clipboard && flags.warnings.isEmpty)
  }

  @Test func anInvalidValueKeepsTheLayerBelow() throws {
    let f = try file(
      """
      [capture]
      delay = true
      delayed = 90
      display = "left"
      [recording]
      fps = 30
      [output]
      save = 1
      template = "{when}"
      """)
    let r = resolveSettings(file: f, environment: ["MIMEO_RECORDING_FPS": "fast"])
    // the file's 30 stands against the environment's bad value; bad file values keep the defaults
    #expect(r.settings.fps == 30 && r.settings.captureDelay == 0 && r.settings.delayedCaptureDelay == 3)
    #expect(r.settings.display == "main" && r.settings.save && r.settings.screenshotTemplate == .screenshots)
    #expect(r.warnings.count == 6, "\(r.warnings)")
    #expect(r.warnings.contains { $0.contains("MIMEO_RECORDING_FPS") && $0.contains("keeping 30") })
  }

  @Test func displayAndNumbersAsShotTookThem() throws {
    #expect(resolveSettings(file: try file("[capture]\ndisplay = \"pointer\"")).settings.display == "pointer")
    #expect(resolveSettings(file: try file("[capture]\ndisplay = \"69733378\"")).settings.display == "69733378")
    // a number, including 1, is a number; 1 is not true
    let one = resolveSettings(file: try file("[capture]\ndelayed = 1\n[output]\nsave = 1"))
    #expect(one.settings.delayedCaptureDelay == 1 && one.settings.save && one.warnings.count == 1)
  }

  @Test func unknownKeysAndPerDisplayLimits() throws {
    let r = resolveSettings(
      file: try file("colour = 1\n[output]\nfolders = 2\n[display.builtin.output]\nfolder = \"~/x\""),
      displaySections: ["builtin"])
    #expect(r.warnings.contains("colour in the config file is not a setting; ignored"))
    #expect(r.warnings.contains("output.folders in the config file is not a setting; ignored"))
    #expect(r.warnings.contains { $0.contains("cannot be set per display") })
    #expect(r.settings.folder == "")
  }

  @Test func bindingsSkipBadOnesWithWarnings() throws {
    let r = resolveSettings(
      file: try file(
        """
        [[hotkeys.binding]]
        keys = "ctrl+opt+cmd+r"
        hold = "record"
        [[hotkeys.binding]]
        keys = "nope"
        [[hotkeys.binding]]
        keys = "cmd+1"
        [[hotkeys.binding]]
        keys = "cmd+2"
        tap = "explode"
        [hotkeys]
        hold = 250
        """))
    #expect(r.settings.holdSeconds == 0.25)
    #expect(r.settings.bindings == [HotkeyBinding(keys: "ctrl+opt+cmd+r", tap: nil, hold: .record)])
    #expect(r.warnings.count == 3, "\(r.warnings)")
    let notAList = resolveSettings(file: try file("[hotkeys]\nbinding = \"hyper+r\""))
    #expect(notAList.settings.bindings == defaultBindings && notAList.warnings.count == 1)
  }

  @Test func audioIsReservedNotRecorded() throws {
    let r = resolveSettings(file: try file("[recording.audio]\nenabled = true"))
    #expect(r.warnings.contains { $0.contains("audio is not recorded yet") })
  }
}

@Suite struct ShotImportTests {
  @Test func shotSettingsBecomeNotchedSettings() throws {
    let shot = try JSONValue.parse(
      #"""
      {"screenshot": {"delay": 5, "save": true, "clipboard": false, "cursor": true},
       "recording": {"duration": 10, "delay": 1, "folder": "~/Movies", "clipboard": true, "cursor": false, "fps": 30},
       "display": "pointer", "sound": false, "hud": true, "outline": false, "banner": true, "notify": false,
       "hotkeys": {"holdMs": 250, "bindings": [{"keys": "hyper+r", "tap": "screenshot", "hold": "record"}]}}
      """#)
    let (text, notes) = try importShot(config: shot, region: "top-quarter\n", notch: "off\n")
    let r = resolveSettings(file: try TOMLDocument(text).root)
    #expect(r.warnings.isEmpty, "\(r.warnings)")
    let s = r.settings
    #expect(s.delayedCaptureDelay == 5 && s.save && !s.clipboard && s.captureCursor)
    #expect(s.recordingDelay == 1 && s.folder == "~/Movies" && !s.recordingCursor && s.fps == 30)
    #expect(s.display == "pointer" && !s.sound && s.hud && !s.outline && s.banner && s.holdSeconds == 0.25)
    #expect(s.preset == .topQuarter && !s.notchCopy)
    #expect(notes.count == 5, "\(notes)")
    // the defaults' comments survive the import
    #expect(text.contains("# fields: {date} {time} {kind} {display} {region}"))
  }

  @Test func badShotValuesKeepTheDefaultsWithANote() throws {
    let (text, notes) = try importShot(
      config: try JSONValue.parse(#"{"recording": {"fps": 500}, "display": 3}"#), region: "sideways", notch: nil)
    #expect(resolveSettings(file: try TOMLDocument(text).root).settings == Settings.standard)
    #expect(notes.count == 3, "\(notes)")
  }
}
