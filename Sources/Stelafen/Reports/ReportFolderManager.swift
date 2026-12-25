import AppKit
import Foundation
import StelafenCore

@MainActor
@Observable
public final class ReportFolderManager {
    private static let bookmarkKey = "stelafen.reportFolderBookmark"

    public private(set) var activeFolderURL: URL
    public private(set) var isUsingCustomFolder: Bool = false
    public private(set) var lastSavedReportURL: URL?
    public private(set) var folderStatusMessage: String?

    public init() {
        let defaultDir = Self.defaultDocumentsReportsDirectory()
        self.activeFolderURL = defaultDir
        restoreBookmarkIfAvailable()
    }

    public static func defaultDocumentsReportsDirectory() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return docs.appendingPathComponent("Stelafen Reports", isDirectory: true)
    }

    public var displayFolderPath: String {
        activeFolderURL.path
    }

    public func chooseCustomFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose Match Report Folder"
        panel.message = "Select Documents, iCloud Drive, Google Drive, OneDrive, or any folder where Stelafen should save timestamped Markdown match reports."
        panel.prompt = "Select Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let bookmark = try url.bookmarkData(
                options: .withSecurityScope,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            UserDefaults.standard.set(bookmark, forKey: Self.bookmarkKey)
            activeFolderURL = url
            isUsingCustomFolder = true
            folderStatusMessage = "Reports will auto-save to: \(url.path)"
        } catch {
            folderStatusMessage = "Could not bookmark selected folder: \(error.localizedDescription)"
        }
    }

    public func resetToDefaultFolder() {
        UserDefaults.standard.removeObject(forKey: Self.bookmarkKey)
        activeFolderURL = Self.defaultDocumentsReportsDirectory()
        isUsingCustomFolder = false
        folderStatusMessage = "Reset to default Documents folder."
    }

    public func saveReport(_ report: GeneratedMatchReport) throws -> URL {
        let scoped = isUsingCustomFolder ? activeFolderURL.startAccessingSecurityScopedResource() : false
        defer {
            if scoped { activeFolderURL.stopAccessingSecurityScopedResource() }
        }

        try FileManager.default.createDirectory(at: activeFolderURL, withIntermediateDirectories: true)
        let targetURL = activeFolderURL.appendingPathComponent(report.filename)
        try report.markdown.write(to: targetURL, atomically: true, encoding: .utf8)
        lastSavedReportURL = targetURL
        folderStatusMessage = "Saved \(report.filename)"
        return targetURL
    }

    public func listSavedReports() -> [URL] {
        let scoped = isUsingCustomFolder ? activeFolderURL.startAccessingSecurityScopedResource() : false
        defer {
            if scoped { activeFolderURL.stopAccessingSecurityScopedResource() }
        }

        guard let items = try? FileManager.default.contentsOfDirectory(
            at: activeFolderURL,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return items
            .filter { $0.pathExtension.lowercased() == "md" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    public func readReportMarkdown(at url: URL) -> String? {
        let scoped = isUsingCustomFolder ? activeFolderURL.startAccessingSecurityScopedResource() : false
        defer {
            if scoped { activeFolderURL.stopAccessingSecurityScopedResource() }
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    public func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    public func revealActiveFolderInFinder() {
        let scoped = isUsingCustomFolder ? activeFolderURL.startAccessingSecurityScopedResource() : false
        defer {
            if scoped { activeFolderURL.stopAccessingSecurityScopedResource() }
        }
        try? FileManager.default.createDirectory(at: activeFolderURL, withIntermediateDirectories: true)
        NSWorkspace.shared.open(activeFolderURL)
    }

    private func restoreBookmarkIfAvailable() {
        guard let data = UserDefaults.standard.data(forKey: Self.bookmarkKey) else { return }
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: .withSecurityScope,
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else {
            return
        }
        activeFolderURL = url
        isUsingCustomFolder = true
        if isStale, let refreshed = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(refreshed, forKey: Self.bookmarkKey)
        }
    }
}
