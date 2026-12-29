import Core
import SwiftUI

extension ProjectColor {
    var color: Color {
        switch self {
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .mint: .mint
        case .teal: .teal
        case .cyan: .cyan
        case .blue: .blue
        case .indigo: .indigo
        case .purple: .purple
        case .pink: .pink
        case .brown: .brown
        case .gray: .gray
        }
    }
}

/// The logo of a project in the shape of an app icon.
struct ProjectLogo: View {
    let project: Project
    var size: CGFloat = 32

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
        Group {
            if let image = project.logo.flatMap(NSImage.init(data:)) {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                shape.fill(project.color.color.gradient)
                    .overlay {
                        Image(systemName: project.symbol)
                            .font(.system(size: size * 0.48, weight: .semibold))
                            .foregroundStyle(.white)
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
    }
}

/// Picks the color, the logo and the GitHub repository of a project.
struct ProjectStylePicker: View {
    @Environment(AppModel.self) private var model
    let project: Project

    @State private var isImporting = false

    private static let symbols = [
        "folder", "star", "heart", "bolt", "flame", "leaf", "globe", "house",
        "briefcase", "cart", "creditcard", "chart.bar", "calendar", "envelope", "phone", "message",
        "person", "person.2", "graduationcap", "book", "pencil", "paintbrush", "camera", "music.note",
        "gamecontroller", "hammer", "wrench.adjustable", "gearshape", "terminal", "server.rack", "cpu", "app",
        "airplane", "car", "bicycle", "figure.run", "fork.knife", "cup.and.saucer", "gift", "sparkles",
    ]
    private let columns = Array(repeating: GridItem(.fixed(28), spacing: 6), count: 8)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(ProjectColor.allCases, id: \.self) { option in
                    Button { change { $0.color = option } } label: {
                        Circle().fill(option.color.gradient)
                            .overlay {
                                if option == project.color {
                                    Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                                }
                            }
                            .frame(width: 24, height: 24)
                    }
                    .accessibilityLabel(option.rawValue.capitalized)
                    .accessibilityAddTraits(option == project.color ? .isSelected : [])
                }
            }
            Divider()
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(Self.symbols, id: \.self) { symbol in
                    let isSelected = project.logo == nil && symbol == project.symbol
                    Button {
                        change {
                            $0.symbol = symbol
                            $0.logo = nil
                        }
                    } label: {
                        Image(systemName: symbol)
                            .frame(width: 28, height: 28)
                            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                            .background(isSelected ? project.color.color : .clear, in: .rect(cornerRadius: 7))
                            .contentShape(.rect)
                    }
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            Divider()
            HStack {
                Button("Choose Image", systemImage: "photo.badge.plus") { isImporting = true }
                    .help("Choose Image")
                Spacer()
                if project.logo != nil {
                    Button("Remove Image", systemImage: "trash") { change { $0.logo = nil } }
                        .help("Remove Image")
                }
            }
            .foregroundStyle(.secondary)
            Divider()
            GitHubRepositoryField(project: project)
        }
        .frame(width: 8 * 28 + 7 * 6)
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .padding(16)
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            let hasAccess = url.startAccessingSecurityScopedResource()
            defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
            guard let logo = NSImage(contentsOf: url)?.logoData else {
                model.failure = "This image cannot be read."
                return
            }
            change { $0.logo = logo }
        }
    }

    private func change(_ change: (inout Project) -> Void) {
        model.perform { try $0.updateProject(project.id, change) }
    }
}

private extension NSImage {
    /// The centered square of the image as a small PNG, because logos are stored in the database.
    var logoData: Data? {
        let side = 256
        guard size.width > 0, size.height > 0,
              let bitmap = NSBitmapImageRep(
                  bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                  bytesPerRow: 0, bitsPerPixel: 0
              ),
              let context = NSGraphicsContext(bitmapImageRep: bitmap)
        else { return nil }
        let scale = CGFloat(side) / min(size.width, size.height)
        let scaled = CGSize(width: size.width * scale, height: size.height * scale)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        draw(in: CGRect(
            x: (CGFloat(side) - scaled.width) / 2, y: (CGFloat(side) - scaled.height) / 2,
            width: scaled.width, height: scaled.height
        ))
        return bitmap.representation(using: .png, properties: [:])
    }
}
