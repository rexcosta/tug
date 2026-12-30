import Foundation

/// Settings that last as long as the test, and leave no file in ~/Library/Preferences.
public final class MemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]

    public override func set(_ value: Any?, forKey key: String) { values[key] = value }
    public override func removeObject(forKey key: String) { values[key] = nil }
    public override func dictionaryRepresentation() -> [String: Any] { values }
    public override func object(forKey key: String) -> Any? { values[key] }
    public override func data(forKey key: String) -> Data? { values[key] as? Data }
    public override func string(forKey key: String) -> String? { values[key] as? String }
    public override func stringArray(forKey key: String) -> [String]? { values[key] as? [String] }
    public override func dictionary(forKey key: String) -> [String: Any]? { values[key] as? [String: Any] }
    public override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
}
