import Testing
@testable import Core

/// These values are stored in the user defaults, so renaming a case would lose the user's choice.
@Test func storedAppearanceValuesAreStable() {
    #expect(Appearance.allCases.map(\.rawValue) == ["system", "light", "dark"])
}
