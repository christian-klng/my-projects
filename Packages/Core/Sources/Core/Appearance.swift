/// The color scheme the user picked in the settings.
public enum Appearance: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark

    public static let storageKey = "appearance"

    public var id: Self { self }
}
