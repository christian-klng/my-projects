import SwiftUI

/// The main window. It shows only an empty state until projects can be created.
struct MainView: View {
    var body: some View {
        Image(systemName: "square.grid.2x2")
            .font(.system(size: 56, weight: .light))
            .foregroundStyle(.tertiary)
            .accessibilityLabel("No projects")
            .frame(minWidth: 320, maxWidth: .infinity, minHeight: 280, maxHeight: .infinity)
    }
}
