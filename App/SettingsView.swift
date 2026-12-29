import Core
import SwiftUI

struct SettingsView: View {
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system
    let model: AppModel?

    var body: some View {
        VStack(spacing: 24) {
            Picker("Appearance", selection: $appearance) {
                ForEach(Appearance.allCases) { option in
                    Image(systemName: option.symbol)
                        .accessibilityLabel(option.label)
                        .help(option.label)
                        .tag(option)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 200)

            if let model {
                Divider()
                DatabaseForm(sync: model.sync)
                Divider()
                GitHubTokenField(github: model.github)
            }
        }
        .frame(width: 340)
        .padding(28)
    }
}

/// The token is only needed for private repositories.
private struct GitHubTokenField: View {
    let github: GitHubController

    @State private var token = ""
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SecureField("GitHub Token", text: $token, prompt: Text("GitHub token"))
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                    .help("Only needed for private repositories. Read access is enough.")
                    .onSubmit(save)
                Button("Save", systemImage: "checkmark", action: save)
                    .labelStyle(.iconOnly)
                    .disabled(token == github.token)
                    .help("Save")
            }
            if let failure { Text(failure).font(.callout).foregroundStyle(.red) }
        }
        .onAppear { token = github.token }
    }

    private func save() {
        do {
            try github.setToken(token)
            token = github.token
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }
}

/// The connection to the shared database. A connection URL pasted into the host fills all fields.
private struct DatabaseForm: View {
    let sync: SyncController

    @State private var settings = DatabaseSettings()
    @State private var password = ""
    @State private var isImporting = false
    @State private var failure: String?

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                field("Host", text: $settings.host)
                TextField("Port", value: $settings.port, format: .number.grouping(.never), prompt: Text("5432"))
                    .frame(width: 64)
                    .help("Port")
            }
            field("Database", text: $settings.database)
            field("User", text: $settings.user)
            SecureField("Password", text: $password, prompt: Text("Password"))
                .help("Password")
                .onSubmit(connect)

            HStack(spacing: 14) {
                Toggle(isOn: $settings.isEncrypted) {
                    Image(systemName: settings.isEncrypted ? "lock.fill" : "lock.open")
                }
                .accessibilityLabel("Encrypted")
                .help(settings.isEncrypted ? "Encrypted" : "Not encrypted. Only use this locally or over a VPN.")

                Button("Certificate", systemImage: "checkmark.seal\(settings.certificate == nil ? "" : ".fill")") {
                    if settings.certificate == nil { isImporting = true } else { settings.certificate = nil }
                }
                .disabled(!settings.isEncrypted)
                .help(settings.certificate == nil ? "Choose the server's own CA certificate" : "Remove CA certificate")

                Spacer()

                if sync.state != .notConfigured {
                    Image(systemName: sync.symbol)
                        .foregroundStyle(.secondary)
                        .contentTransition(.symbolEffect(.replace))
                        .accessibilityLabel(sync.label)
                        .help(sync.label)
                    Button("Disconnect", systemImage: "xmark", action: disconnect)
                        .help("Disconnect")
                }
                Button("Connect", systemImage: "arrow.right", action: connect)
                    .buttonStyle(.borderedProminent)
                    .disabled(!settings.isComplete)
                    .help("Connect")
            }
            .toggleStyle(.button)
            .labelStyle(.iconOnly)
            .padding(.top, 4)

            if let message = failure ?? sync.failureMessage {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .textFieldStyle(.roundedBorder)
        .labelsHidden()
        .onAppear {
            settings = sync.settings
            password = settings.isComplete ? sync.savedPassword() : ""
        }
        .onChange(of: settings.host) {
            guard let parsed = DatabaseSettings.parse(settings.host) else { return }
            settings = parsed.settings
            password = parsed.password
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.x509Certificate, .data]) { result in
            guard case .success(let url) = result else { return }
            let text = try? String(contentsOf: url, encoding: .utf8)
            if let text, text.contains("BEGIN CERTIFICATE") {
                settings.certificate = text
                failure = nil
            } else {
                failure = "This is not a certificate in PEM format."
            }
        }
    }

    private func field(_ name: String, text: Binding<String>) -> some View {
        TextField(name, text: text, prompt: Text(name)).help(name)
    }

    private func connect() {
        guard settings.isComplete else { return }
        perform { try sync.connect(settings, password: password) }
    }

    private func disconnect() {
        perform {
            try sync.disconnect()
            settings = sync.settings
            password = ""
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }
}

private extension SyncController {
    var failureMessage: String? {
        switch state {
        case .failed(let message): message
        case .offline: SyncFailure.unreachable.localizedDescription
        default: nil
        }
    }
}

private extension Appearance {
    var symbol: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }

    var label: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}
