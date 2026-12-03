import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func identifier(for path: String) -> String {
    guard let bundle = Bundle(path: path),
          bundle.object(forInfoDictionaryKey: "CFBundleExecutable") as? String == "TrackpadNotify",
          let identifier = bundle.bundleIdentifier else {
        fail("Expected a Trackpad Notify app at \(path)")
    }
    return identifier
}

guard CommandLine.arguments.count == 3 else {
    fail("Usage: swift Scripts/migrate-settings.swift OLD_APP NEW_APP")
}
let source = identifier(for: CommandLine.arguments[1])
let target = identifier(for: CommandLine.arguments[2])
guard source != target else { fail("Both copies already use the same preferences domain.") }
guard let original = UserDefaults.standard.persistentDomain(forName: source) else {
    fail("No saved settings found for the old app.")
}
let defaults = UserDefaults.standard
var migrated = defaults.persistentDomain(forName: target) ?? [:]
for key in ["Zulip", "ChatGPT", "pattern.Zulip", "pattern.ChatGPT", "pattern.Question", "pattern.Approval",
            "color.Zulip", "color.ChatGPT", "color.Question", "color.Approval", "explorerRhythm", "hapticVolumePercent", "zuliprc", "loginPreference"]
where migrated[key] == nil {
    // With no login preference recorded, first launch registers the new app's own login item.
    if key == "loginPreference", (original[key] as? NSNumber)?.boolValue == true { continue }
    migrated[key] = original[key]
}
defaults.setPersistentDomain(migrated, forName: target)
guard defaults.synchronize() else { fail("Could not save the migrated settings.") }
