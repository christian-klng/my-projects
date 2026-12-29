import SwiftUI

/// Common emojis, and the system's picker for all others.
struct EmojiPicker: View {
    let selection: String?
    let onSelect: (String?) -> Void

    @State private var input = ""
    @FocusState private var isInputFocused: Bool

    private static let common = [
        "🔥", "⭐️", "💡", "🎯", "🚀", "🐛", "🔧", "🎨",
        "📝", "📦", "📅", "📞", "✉️", "💬", "💶", "🛒",
        "🔒", "🧪", "📈", "🌱", "🏠", "✈️", "❤️", "🎉",
    ]

    var body: some View {
        VStack(spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: 4), count: 8), spacing: 4) {
                ForEach(Self.common, id: \.self) { emoji in
                    Button { onSelect(emoji) } label: {
                        Text(emoji).font(.title3).frame(width: 28, height: 28)
                            .background(.primary.opacity(emoji == selection ? 0.12 : 0), in: .rect(cornerRadius: 7))
                    }
                }
            }
            HStack {
                Button("All Emojis", systemImage: "face.smiling") {
                    isInputFocused = true
                    NSApp.orderFrontCharacterPalette(nil)
                }
                .help("All Emojis")
                // The system's picker types into the focused field.
                TextField("Emoji", text: $input, prompt: Text(verbatim: ""))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 44)
                    .focused($isInputFocused)
                    .onChange(of: input) {
                        if let emoji = input.last(where: \.isEmoji) { onSelect(String(emoji)) }
                    }
                Spacer()
                if selection != nil {
                    Button("Remove", systemImage: "xmark.circle") { onSelect(nil) }
                        .help("Remove")
                }
            }
            .foregroundStyle(.secondary)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .padding(14)
    }
}

extension Character {
    /// Digits and symbols such as `#` can be part of an emoji, but are none on their own.
    var isEmoji: Bool {
        guard let first = unicodeScalars.first else { return false }
        return first.properties.isEmojiPresentation || (first.properties.isEmoji && unicodeScalars.count > 1)
    }
}
