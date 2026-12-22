import AppIntents
import Foundation

// «Hey Siri, Inzo»: opens Inzo (or brings it forward) and turns the assistant on.
// The app reads the flag (shared_preferences keeps its values in UserDefaults
// under "flutter.") when it starts or comes back, and clears it.
@available(iOS 16.0, *)
struct OpenInzoAssistant: AppIntent {
  static var title: LocalizedStringResource = "Inzo assistant"
  static var description = IntentDescription("Opens Inzo with its assistant listening.")
  static var openAppWhenRun: Bool = true

  @MainActor
  func perform() async throws -> some IntentResult {
    UserDefaults.standard.set(Int(Date().timeIntervalSince1970 * 1000), forKey: "flutter.siri_assistant")
    return .result()
  }
}

// AS5 (22-12): a command without opening Inzo first — Siri (or the Action button / a Lock Screen
// shortcut) asks «چی کار کنم؟», then Inzo opens and does it. Only from this intent: a link from
// a web page can't pass a command.
@available(iOS 16.0, *)
struct AskInzo: AppIntent {
  static var title: LocalizedStringResource = "Tell Inzo"
  static var description = IntentDescription("Say or type a command and Inzo does it.")
  static var openAppWhenRun: Bool = true

  @Parameter(title: "Command", requestValueDialog: IntentDialog("چی کار کنم؟"))
  var command: String

  static var parameterSummary: some ParameterSummary { Summary("Tell Inzo \(\.$command)") }

  @MainActor
  func perform() async throws -> some IntentResult {
    UserDefaults.standard.set(String(command.prefix(300)), forKey: "flutter.siri_say")
    UserDefaults.standard.set(Int(Date().timeIntervalSince1970 * 1000), forKey: "flutter.siri_assistant")
    return .result()
  }
}

@available(iOS 16.0, *)
struct InzoShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: OpenInzoAssistant(),
      phrases: [
        "\(.applicationName)",
        "\(.applicationName) go",
        "Open \(.applicationName) assistant",
      ]
    )
    AppShortcut(
      intent: AskInzo(),
      phrases: [
        "Tell \(.applicationName)",
        "Ask \(.applicationName)",
      ]
    )
  }
}
