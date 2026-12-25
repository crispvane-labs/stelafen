import StelafenCore
import SwiftUI

public struct APIKeyListView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var appState: AppState

    @State private var revealedRowIDs: Set<UUID> = []
    @State private var keyDrafts: [UUID: String] = [:]
    @State private var labelDrafts: [UUID: String] = [:]
    @State private var statusMessage: String?
    @State private var isTestingChain: Bool = false

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        let palette = MonochromeColors(isDark: colorScheme == .dark)
        let _ = appState.apiKeyRevision
        let entries = appState.apiKeyManager.entries

        VStack(alignment: .leading, spacing: 12) {
            Text("Add one or more AI API keys in top-down fallback priority order. Type a plain-text label on the left and paste your API key on the right. Keys are stored in your local macOS Keychain (with an owner-only AES-GCM sandbox fallback on ad-hoc test builds).")
                .font(.system(size: 13))
                .foregroundStyle(palette.primaryText)

            // Column headers
            HStack(spacing: 8) {
                Text("#")
                    .frame(width: 24, alignment: .leading)
                Text("API Key Label (Plain Text)")
                    .frame(width: 170, alignment: .leading)
                Text("AI API Key (Keychain)")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("Provider")
                    .frame(width: 118, alignment: .leading)
                Text("Order")
                    .frame(width: 126, alignment: .trailing)
            }
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(palette.primaryText)

            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                apiKeyRow(entry: entry, index: index, total: entries.count, palette: palette)
            }

            HStack(spacing: 10) {
                MonochromeActionButton("+ Add API Key") {
                    let added = appState.apiKeyManager.addEntry()
                    labelDrafts[added.id] = added.label
                    keyDrafts[added.id] = ""
                    appState.apiKeyRevision += 1
                    statusMessage = "Added fallback row #\(appState.apiKeyManager.entries.count)."
                }

                MonochromeActionButton(
                    isTestingChain ? "Testing Fallback Chain..." : "Test Active Fallback Chain",
                    isSelected: isTestingChain
                ) {
                    Task { await runFallbackTest() }
                }
                .disabled(isTestingChain)

                Spacer()

                let configuredCount = appState.apiKeyManager.resolvedFallbackChain().count
                Text("\(configuredCount) active key\(configuredCount == 1 ? "" : "s")")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
            }

            if let statusMessage {
                Text(statusMessage)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.primaryText)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(palette.border, lineWidth: 1)
                    )
            }
        }
        .onAppear {
            syncDraftsFromStore()
        }
    }

    @ViewBuilder
    private func apiKeyRow(
        entry: APIKeyEntryMetadata,
        index: Int,
        total: Int,
        palette: MonochromeColors
    ) -> some View {
        let isRevealed = revealedRowIDs.contains(entry.id)

        HStack(spacing: 8) {
            Text("#\(index + 1)")
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(palette.primaryText)
                .frame(width: 24, alignment: .leading)

            // Left textbox: Plain-text label
            TextField(
                "Label (e.g. Gemini Free)",
                text: Binding(
                    get: { labelDrafts[entry.id] ?? entry.label },
                    set: { newValue in
                        labelDrafts[entry.id] = newValue
                        appState.apiKeyManager.updateLabel(newValue, for: entry.id)
                        appState.apiKeyRevision += 1
                    }
                )
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12))
            .foregroundStyle(palette.primaryText)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(width: 170)
            .background(palette.windowBackground)
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(palette.border, lineWidth: 1.2)
            )
            .accessibilityLabel("Plain text label for API key priority \(index + 1)")

            // Right textbox: API Key (masked by default, saved to macOS Keychain)
            Group {
                if isRevealed {
                    TextField(
                        "Paste AI API key",
                        text: secretBinding(for: entry.id)
                    )
                } else {
                    SecureField(
                        "Paste AI API key",
                        text: secretBinding(for: entry.id)
                    )
                }
            }
            .textFieldStyle(.plain)
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(palette.primaryText)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(palette.windowBackground)
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(palette.border, lineWidth: 1.2)
            )
            .accessibilityLabel("API key value for priority \(index + 1)")

            // Inline Provider Picker
            Picker(
                "",
                selection: Binding(
                    get: { entry.provider },
                    set: { newProvider in
                        appState.apiKeyManager.updateProvider(newProvider, for: entry.id)
                        appState.apiKeyRevision += 1
                    }
                )
            ) {
                ForEach(AIProvider.allCases) { provider in
                    Text(provider.displayName).tag(provider)
                }
            }
            .labelsHidden()
            .accessibilityLabel("AI provider for priority \(index + 1), \(entry.effectiveDisplayLabel)")
            .frame(width: 118)

            // Row controls: Reveal, Up, Down, Remove
            HStack(spacing: 4) {
                MonochromeActionButton(isRevealed ? "Hide" : "Show", isSelected: isRevealed) {
                    if isRevealed {
                        revealedRowIDs.remove(entry.id)
                    } else {
                        revealedRowIDs.insert(entry.id)
                    }
                }

                MonochromeActionButton("↑") {
                    appState.apiKeyManager.moveUp(id: entry.id)
                    appState.apiKeyRevision += 1
                }
                .disabled(index == 0)
                .accessibilityLabel("Move \(entry.effectiveDisplayLabel) up in fallback priority")

                MonochromeActionButton("↓") {
                    appState.apiKeyManager.moveDown(id: entry.id)
                    appState.apiKeyRevision += 1
                }
                .disabled(index == total - 1)
                .accessibilityLabel("Move \(entry.effectiveDisplayLabel) down in fallback priority")

                MonochromeActionButton("×") {
                    appState.apiKeyManager.removeEntry(id: entry.id)
                    revealedRowIDs.remove(entry.id)
                    keyDrafts.removeValue(forKey: entry.id)
                    labelDrafts.removeValue(forKey: entry.id)
                    syncDraftsFromStore()
                    appState.apiKeyRevision += 1
                }
                .accessibilityLabel("Remove \(entry.effectiveDisplayLabel)")
            }
        }
    }

    private func secretBinding(for id: UUID) -> Binding<String> {
        Binding(
            get: { keyDrafts[id] ?? appState.apiKeyManager.secret(for: id) },
            set: { newValue in
                keyDrafts[id] = newValue
                do {
                    try appState.apiKeyManager.saveSecret(newValue, for: id)
                    appState.apiKeyRevision += 1
                } catch {
                    statusMessage = error.localizedDescription
                }
            }
        )
    }

    private func syncDraftsFromStore() {
        for entry in appState.apiKeyManager.entries {
            labelDrafts[entry.id] = entry.label
            keyDrafts[entry.id] = appState.apiKeyManager.secret(for: entry.id)
        }
    }

    private func runFallbackTest() async {
        isTestingChain = true
        defer { isTestingChain = false }

        let keys = appState.apiKeyManager.resolvedFallbackChain()
        let prompt = AIRequestPrompt(
            systemPrompt: "Reply with exactly one word: OK",
            userPrompt: "Connectivity check",
            expectJSON: false,
            maxTokens: 16
        )

        do {
            let result = try await appState.aiClient.complete(
                prompt: prompt,
                keys: keys,
                consentGranted: appState.aiDataConsentGranted
            )
            let skippedNote = result.fallbackAttempts.isEmpty
                ? ""
                : " (fell back past \(result.fallbackAttempts.count) earlier key\(result.fallbackAttempts.count == 1 ? "" : "s"))"
            statusMessage = "Connected via \"\(result.usedKeyLabel)\" (\(result.usedProvider.displayName))\(skippedNote)."
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}
