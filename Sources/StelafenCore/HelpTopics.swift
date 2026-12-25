import Foundation

public enum HelpTopicID: String, CaseIterable, Codable, Sendable, Identifiable {
    case featuresAndUsage
    case legalAndLicenses
    case privacyAndSecurity
    case reportAConcern
    case thirdPartyNotices

    public var id: String { rawValue }

    /// Alphabetically ordered nested Help menu items placed below "Search Help".
    /// Strictly excludes "About" (placed under the Stelafen app menu on macOS)
    /// and excludes search-operator reference items.
    public static var alphabeticalMenuItems: [HelpTopicID] {
        allCases.sorted { $0.menuTitle.localizedCaseInsensitiveCompare($1.menuTitle) == .orderedAscending }
    }

    public var menuTitle: String {
        switch self {
        case .featuresAndUsage: return "Features and Usage guide"
        case .legalAndLicenses: return "Legal & Licenses"
        case .privacyAndSecurity: return "Privacy & Security"
        case .reportAConcern: return "Report a Concern"
        case .thirdPartyNotices: return "Third Party Notices & Consent"
        }
    }

    public var windowIdentifier: String {
        "help-\(rawValue)"
    }

    public var bodyMarkdown: String {
        switch self {
        case .featuresAndUsage:
            return """
            # Features and Usage Guide

            **Stelafen** is a monochrome macOS AI chess studio designed for accessibility, clarity, and adaptive learning.

            - **Historical Chess Pieces:** Enter a **Country of Origin** and **Year** to generate monochrome inverse-outline vector chess pieces adapted to both board square polarity and Light/Dark appearance.
            - **AI API Keys (Top-Down Fallback):** Add one or more labeled API keys in Settings. Keys are stored in your local macOS Keychain and tried strictly top-down if a provider hits rate limits or errors.
            - **Adaptive Opponent:** Stelafen tracks your last match performance locally and calibrates the next game slightly above your skill level.
            - **Timestamped Markdown Match Reports:** Every completed match saves a date- and timezone-stamped Markdown report with turn-by-turn notation, inter-turn durations, and plain-English coaching to your chosen Documents, iCloud Drive, Google Drive, or OneDrive folder.
            - **Shortcut Mapping:** All keyboard shortcuts start unassigned by default. Assign custom shortcuts anytime in **Settings -> Shortcut Mapping**.
            """
        case .legalAndLicenses:
            return """
            # Legal & Licenses

            - **Software License:** MIT License, Copyright © 2026 CrispVane Labs.
            - **Trademark Notice:** The **Stelafen** and **CrispVane Labs** names, logos, and store assets are reserved trademarks and are not covered by the MIT source license.
            - **Compliance:** Designed in accordance with Australian and international privacy, consumer, copyright, and app store guidelines.
            """
        case .privacyAndSecurity:
            return """
            # Privacy & Security

            - **Zero-PII Local-First Architecture:** Stelafen requires no user account, collects zero analytics or telemetry, and stores your skill history and match reports locally on your Mac.
            - **macOS Keychain Protection:** API keys are stored primarily in your local macOS Keychain (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`). On ad-hoc signed local test builds where Keychain entitlements are unavailable, Stelafen falls back to an owner-only (`0600`) AES-GCM encrypted file inside its App Sandbox container.
            - **App Sandbox & Security-Scoped Bookmarks:** File access is strictly limited to the app's sandboxed Documents container and folders you explicitly authorize via the macOS folder picker.
            - **Minimized AI Requests:** When AI sharing is enabled, only chess positions (FEN), move notation/durations/quality, and Country/Year prompts are sent — calendar dates, wall-clock timestamps, and city/timezone codes stay local.
            - **Public Privacy Policy:** https://crispvanelabs.com
            """
        case .reportAConcern:
            return """
            # Report a Concern

            If you encounter a bug, accessibility barrier, unexpected AI output, or security vulnerability in Stelafen:

            - Visit the official support and security portal at **https://crispvanelabs.com**.
            - For security vulnerabilities, please submit a private report rather than posting details publicly.
            """
        case .thirdPartyNotices:
            return """
            # Third Party Notices & Consent

            - **First-Party Frameworks Only:** Stelafen is built exclusively on Apple's native macOS frameworks (SwiftUI, AppKit, Foundation, Security, ServiceManagement).
            - **Optional Third-Party AI Providers:** If you add an API key and grant explicit consent in Settings, Stelafen sends only the chess position (FEN), move list, or piece-generation prompt (Country of Origin + Year) directly from your Mac to your chosen provider (Google Gemini, OpenAI, Anthropic, Groq, or OpenRouter).
            - **Revoke Anytime:** You can disable AI data sharing or remove keys at any time and continue playing completely offline.
            """
        }
    }
}

public enum HelpSearchEngine {
    /// Evaluates Boolean queries (`AND`, `OR`, `NOT`, `-exclude`, `"exact phrase"`) across Help topics.
    public static func search(_ query: String, in topics: [HelpTopicID] = HelpTopicID.alphabeticalMenuItems) -> [HelpTopicID] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return topics }

        let tokens = tokenize(trimmed)
        return topics.filter { topic in
            let haystack = (topic.menuTitle + "\n" + topic.bodyMarkdown).lowercased()
            return evaluate(tokens: tokens, against: haystack)
        }
    }

    private enum Token: Equatable {
        case term(String)
        case excluded(String)
        case andOp
        case orOp
        case notOp
    }

    private static func tokenize(_ query: String) -> [Token] {
        var result: [Token] = []
        var index = query.startIndex

        while index < query.endIndex {
            let ch = query[index]
            if ch.isWhitespace {
                index = query.index(after: index)
                continue
            }

            if ch == "\"" {
                let start = query.index(after: index)
                if let end = query[start...].firstIndex(of: "\"") {
                    let phrase = String(query[start..<end]).lowercased()
                    if !phrase.isEmpty {
                        result.append(.term(phrase))
                    }
                    index = query.index(after: end)
                } else {
                    let phrase = String(query[start...]).lowercased()
                    if !phrase.isEmpty {
                        result.append(.term(phrase))
                    }
                    break
                }
                continue
            }

            var end = index
            while end < query.endIndex && !query[end].isWhitespace {
                end = query.index(after: end)
            }
            let raw = String(query[index..<end])
            switch raw {
            case "AND":
                result.append(.andOp)
            case "OR":
                result.append(.orOp)
            case "NOT":
                result.append(.notOp)
            default:
                if raw.hasPrefix("-") && raw.count > 1 {
                    result.append(.excluded(String(raw.dropFirst()).lowercased()))
                } else {
                    result.append(.term(raw.lowercased()))
                }
            }
            index = end
        }
        return result
    }

    private static func evaluate(tokens: [Token], against haystack: String) -> Bool {
        guard !tokens.isEmpty else { return true }
        var currentResult: Bool?
        var pendingOr = false
        var negateNext = false

        for token in tokens {
            switch token {
            case .andOp:
                pendingOr = false
            case .orOp:
                pendingOr = true
            case .notOp:
                negateNext = true
            case .excluded(let word):
                let matches = !haystack.contains(word)
                currentResult = combine(currentResult, with: matches, useOr: false)
                pendingOr = false
                negateNext = false
            case .term(let word):
                let rawMatch = haystack.contains(word)
                let matches = negateNext ? !rawMatch : rawMatch
                currentResult = combine(currentResult, with: matches, useOr: pendingOr)
                pendingOr = false
                negateNext = false
            }
        }
        return currentResult ?? true
    }

    private static func combine(_ lhs: Bool?, with rhs: Bool, useOr: Bool) -> Bool {
        guard let lhs else { return rhs }
        return useOr ? (lhs || rhs) : (lhs && rhs)
    }
}
