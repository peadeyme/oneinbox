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
  }
}
