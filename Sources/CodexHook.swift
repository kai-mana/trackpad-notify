import Foundation

// Forward a lifecycle signal only. Hook input may contain sensitive tool arguments.
@main
enum CodexHook {
    static func main() {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        guard let payload = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any],
              let hook = payload["hook_event_name"] as? String else { return }
        var info: [String: String] = [:]
        switch hook {
        case "PermissionRequest":
            info["event"] = "approval"
        case "PreToolUse", "PostToolUse":
            guard let tool = payload["tool_name"] as? String,
                  ["request_user_input", "functions.request_user_input"].contains(tool),
                  let session = payload["session_id"] as? String,
                  let call = payload["tool_use_id"] as? String else { return }
            info["event"] = hook == "PreToolUse" ? "question" : "resolved"
            info["request"] = session + "/" + call
        default: return
        }
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name("io.github.kai-mana.trackpad-notify.codex-event"),
            object: nil, userInfo: info, deliverImmediately: true)
    }
}
