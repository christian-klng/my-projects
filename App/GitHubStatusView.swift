import Core
import SwiftUI

/// One line about the GitHub repository of a project. Every part opens its page on GitHub.
struct GitHubStatusView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let repository: String
    /// Whether there is room for issues, pull requests and checks.
    let isDetailed: Bool

    var body: some View {
        HStack(spacing: 10) {
            if let status = model.github.status(of: repository) {
                if let release = status.release {
                    item(release, symbol: "tag", label: "Latest release: \(release)", page: "releases/latest")
                }
                TimelineView(.periodic(from: .now, by: 3600)) { timeline in
                    if let days = status.daysSinceLastCommit(now: timeline.date) {
                        item(
                            "\(days)d", symbol: "clock",
                            label: days == 1 ? "1 day since the last commit" : "\(days) days since the last commit",
                            page: "commits"
                        )
                    }
                }
                .fixedSize()
                if isDetailed {
                    item(
                        "\(status.openIssues)", symbol: "smallcircle.filled.circle",
                        label: "Open issues: \(status.openIssues)", page: "issues"
                    )
                    if let count = status.openPullRequests {
                        item(
                            "\(count)", symbol: "arrow.triangle.pull",
                            label: "Open pull requests: \(count)", page: "pulls"
                        )
                    }
                    if let checks = status.checks {
                        item(nil, symbol: checks.symbol, label: checks.label, page: "actions")
                            .foregroundStyle(checks.color)
                    }
                }
            }
            if let failure = model.github.failure(of: repository) {
                item(nil, symbol: "exclamationmark.triangle", label: failure.localizedDescription, page: "")
            }
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
        .buttonStyle(.plain)
    }

    private func item(_ text: String?, symbol: String, label: String, page: String) -> some View {
        Button {
            guard let url = URL(string: "https://github.com/\(repository)/\(page)") else { return }
            openURL(url)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: symbol)
                if let text { Text(text).lineLimit(1).truncationMode(.middle) }
            }
            .contentShape(.rect)
        }
        .accessibilityLabel(label)
        .help(label)
    }
}

private extension RepositoryStatus.Checks {
    var symbol: String {
        switch self {
        case .passing: "checkmark.circle.fill"
        case .failing: "xmark.circle.fill"
        case .running: "circle.dotted"
        }
    }

    var color: Color {
        switch self {
        case .passing: .green
        case .failing: .red
        case .running: .orange
        }
    }

    var label: String {
        switch self {
        case .passing: "Checks passed"
        case .failing: "Checks failed"
        case .running: "Checks running"
        }
    }
}

/// Links a project to a repository. Takes `owner/name` or an address copied from GitHub.
struct GitHubRepositoryField: View {
    @Environment(AppModel.self) private var model
    let project: Project

    @State private var text = ""
    @State private var isInvalid = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "chevron.left.forwardslash.chevron.right").foregroundStyle(.secondary)
                TextField("GitHub Repository", text: $text, prompt: Text(verbatim: "GitHub: owner/name"))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(save)
            }
            if let message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { text = project.githubRepo ?? "" }
        .onChange(of: text) { isInvalid = false }
        .onDisappear(perform: save)
    }

    private var message: String? {
        if isInvalid { return "Use the form owner/name." }
        return project.githubRepo.flatMap(model.github.failure)?.localizedDescription
    }

    private func save() {
        let isEmpty = text.allSatisfy(\.isWhitespace)
        let repository = GitHubClient.repository(from: text)
        isInvalid = !isEmpty && repository == nil
        guard !isInvalid, repository != project.githubRepo else { return }
        model.perform { try $0.updateProject(project.id) { $0.githubRepo = repository } }
        if let repository { text = repository }
    }
}
