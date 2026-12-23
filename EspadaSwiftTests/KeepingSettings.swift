import XCTest

extension XCTestCase {
    /// Runs `body`, then puts every `espada.` setting back as it was. The app remembers the place,
    /// the recent verses and the last word looked up, and the next test would open with them.
    @MainActor
    func keepingSettings(_ body: () throws -> Void) rethrows {
        let putBack = Self.settingsKept()
        defer { putBack() }
        try body()
    }

    /// For a test that waits: what puts the settings back as they are now, to `defer`.
    @MainActor
    static func settingsKept() -> () -> Void {
        let defaults = UserDefaults.standard
        let saved = defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("espada.") }
        return {
            let now = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("espada.") }
            for key in Set(now).union(saved.keys) {
                if let value = saved[key] { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
    }
}
