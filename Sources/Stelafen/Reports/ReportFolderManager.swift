import AppKit
import Foundation
import StelafenCore

@MainActor
@Observable
public final class ReportFolderManager {
    private static let bookmarkKey = "stelafen.reportFolderBookmark"
    private static let bestMoveBookmarkKey = "stelafen.bestMoveFolderBookmark"

    public private(set) var activeFolderURL: URL
    public private(set) var isUsingCustomFolder: Bool = false
    public private(set) var lastSavedReportURL: URL?
    public private(set) var folderStatusMessage: String?

    public private(set) var customBestMoveFolderURL: URL?
    public private(set) var lastSavedBestMoveURL: URL?
    public private(set) var bestMoveFolderStatusMessage: String?

    public init() {
        let defaultDir = Self.defaultDocumentsReportsDirectory()
        self.activeFolderURL = defaultDir
        restoreBookmarkIfAvailable()
        restoreBestMoveBookmarkIfAvailable()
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

    public static let maxReportFileBytes = 2 * 1024 * 1024 // 2 MB

    public func readReportMarkdown(at url: URL) -> String? {
        let scoped = isUsingCustomFolder ? activeFolderURL.startAccessingSecurityScopedResource() : false
        defer {
            if scoped { activeFolderURL.stopAccessingSecurityScopedResource() }
        }
        guard url.standardizedFileURL.deletingLastPathComponent() == activeFolderURL.standardizedFileURL,
              url.pathExtension.lowercased() == "md",
              let attrs = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              attrs.isRegularFile == true,
              let size = attrs.fileSize,
              size <= Self.maxReportFileBytes else {
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    public func revealInFinder(_ url: URL) {
        let scoped = isUsingCustomFolder ? activeFolderURL.startAccessingSecurityScopedResource() : false
        defer {
            if scoped { activeFolderURL.stopAccessingSecurityScopedResource() }
        }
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

    // MARK: - Generated Chess Pieces Nested Subfolder Storage (Same Root as Markdown Reports)

    public var generatedPiecesRootURL: URL {
        activeFolderURL.appendingPathComponent("Generated Chess Pieces", isDirectory: true)
    }

    public struct SavedPieceSetFolderRecord: Identifiable, Equatable, Sendable {
        public let id: String
        public let pieceSet: HistoricalPieceSet
        public let folderURL: URL?

        public init(pieceSet: HistoricalPieceSet, folderURL: URL?) {
            self.id = folderURL?.path ?? pieceSet.id
            self.pieceSet = pieceSet
            self.folderURL = folderURL
        }
    }

    /// Saves a generated chess piece set's offline image files (6 PNG + 6 SVG) and `piece_set.json`
    /// into `<ActiveReportFolder>/Generated Chess Pieces/<Country>_<Year>_<Timestamp>/`.
    @discardableResult
    public func saveGeneratedPieceSet(
        _ set: HistoricalPieceSet,
        pngImages: [ChessPieceType: Data]
    ) throws -> URL {
        let scoped = isUsingCustomFolder ? activeFolderURL.startAccessingSecurityScopedResource() : false
        defer {
            if scoped { activeFolderURL.stopAccessingSecurityScopedResource() }
        }

        let folderName = HistoricalPieceSet.makeSubfolderName(
            country: set.countryOfOrigin,
            year: set.year,
            date: set.generatedAt,
            timeZone: .current
        )
        let targetDir = generatedPiecesRootURL.appendingPathComponent(folderName, isDirectory: true)
        try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)

        // 1. Save offline piece_set.json metadata & vector paths
        let jsonData = try JSONEncoder().encode(set)
        try jsonData.write(to: targetDir.appendingPathComponent("piece_set.json"), options: .atomic)

        // 2. Save crisp monochrome SVG and PNG image files for all 6 piece types
        for type in ChessPieceType.allCases {
            let svg = set.svgDocument(for: type)
            try svg.write(to: targetDir.appendingPathComponent("\(type.rawValue).svg"), atomically: true, encoding: .utf8)
            if let png = pngImages[type] {
                try png.write(to: targetDir.appendingPathComponent("\(type.rawValue).png"), options: .atomic)
            }
        }

        return targetDir
    }

    /// Lists all saved generated chess piece sets from `<ActiveReportFolder>/Generated Chess Pieces/`.
    /// Automatically exports any legacy cached sets (e.g. from Application Support) that do not yet
    /// have a nested timestamped image subfolder in the active report folder so all previously generated
    /// piece sets have real `.png`, `.svg`, and `piece_set.json` files inside `Generated Chess Pieces/`.
    public func listSavedPieceSets(
        legacyFallbackSets: [HistoricalPieceSet] = [],
        renderPNGs: ((HistoricalPieceSet) -> [ChessPieceType: Data])? = nil
    ) -> [SavedPieceSetFolderRecord] {
        let scoped = isUsingCustomFolder ? activeFolderURL.startAccessingSecurityScopedResource() : false
        defer {
            if scoped { activeFolderURL.stopAccessingSecurityScopedResource() }
        }

        var records: [SavedPieceSetFolderRecord] = []
        var seenKeys: Set<String> = []

        if let subdirs = try? FileManager.default.contentsOfDirectory(
            at: generatedPiecesRootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            let sortedDirs = subdirs.sorted { $0.lastPathComponent > $1.lastPathComponent }
            for dir in sortedDirs {
                let jsonURL = dir.appendingPathComponent("piece_set.json")
                if let data = try? Data(contentsOf: jsonURL),
                   let decoded = try? JSONDecoder().decode(HistoricalPieceSet.self, from: data) {
                    records.append(SavedPieceSetFolderRecord(pieceSet: decoded, folderURL: dir))
                    seenKeys.insert(decoded.id)
                }
            }
        }

        // Automatically export any legacy cached set that isn't yet written into Generated Chess Pieces/
        for legacy in legacyFallbackSets where !seenKeys.contains(legacy.id) {
            if let renderPNGs {
                let pngs = renderPNGs(legacy)
                if let exportedDir = try? writePieceSetSubfolder(legacy, pngImages: pngs) {
                    records.append(SavedPieceSetFolderRecord(pieceSet: legacy, folderURL: exportedDir))
                    seenKeys.insert(legacy.id)
                    continue
                }
            }
            records.append(SavedPieceSetFolderRecord(pieceSet: legacy, folderURL: nil))
            seenKeys.insert(legacy.id)
        }

        return records
    }

    private func writePieceSetSubfolder(
        _ set: HistoricalPieceSet,
        pngImages: [ChessPieceType: Data]
    ) throws -> URL {
        let folderName = HistoricalPieceSet.makeSubfolderName(
            country: set.countryOfOrigin,
            year: set.year,
            date: set.generatedAt,
            timeZone: .current
        )
        let targetDir = generatedPiecesRootURL.appendingPathComponent(folderName, isDirectory: true)
        try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)

        let jsonData = try JSONEncoder().encode(set)
        try jsonData.write(to: targetDir.appendingPathComponent("piece_set.json"), options: .atomic)

        for type in ChessPieceType.allCases {
            let svg = set.svgDocument(for: type)
            try svg.write(to: targetDir.appendingPathComponent("\(type.rawValue).svg"), atomically: true, encoding: .utf8)
            if let png = pngImages[type] {
                try png.write(to: targetDir.appendingPathComponent("\(type.rawValue).png"), options: .atomic)
            }
        }
        return targetDir
    }

    public func revealGeneratedPiecesRootInFinder() {
        let scoped = isUsingCustomFolder ? activeFolderURL.startAccessingSecurityScopedResource() : false
        defer {
            if scoped { activeFolderURL.stopAccessingSecurityScopedResource() }
        }
        try? FileManager.default.createDirectory(at: generatedPiecesRootURL, withIntermediateDirectories: true)
        NSWorkspace.shared.open(generatedPiecesRootURL)
    }

    // MARK: - Best Move Recommendations Nested Folder Storage

    public var effectiveBestMoveBaseURL: URL {
        customBestMoveFolderURL ?? activeFolderURL
    }

    public var bestMoveRecommendationsRootURL: URL {
        effectiveBestMoveBaseURL.appendingPathComponent("Best Move Recommendations", isDirectory: true)
    }

    public var displayBestMoveFolderPath: String {
        bestMoveRecommendationsRootURL.path
    }

    public func chooseBestMoveFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose Best Move Recommendations Folder"
        panel.message = "Select the folder where Stelafen should save Best Move Recommendations Markdown files."
        panel.prompt = "Select Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = effectiveBestMoveBaseURL

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let bookmark = try url.bookmarkData(
                options: .withSecurityScope,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            UserDefaults.standard.set(bookmark, forKey: Self.bestMoveBookmarkKey)
            customBestMoveFolderURL = url
            bestMoveFolderStatusMessage = "Best Move Recommendations will auto-save under: \(url.path)"
        } catch {
            bestMoveFolderStatusMessage = "Could not bookmark selected folder: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func saveBestMoveReport(_ report: GeneratedBestMoveReport) throws -> URL {
        let baseURL = effectiveBestMoveBaseURL
        let needsScope = (customBestMoveFolderURL != nil) || isUsingCustomFolder
        let scoped = needsScope ? baseURL.startAccessingSecurityScopedResource() : false
        defer {
            if scoped { baseURL.stopAccessingSecurityScopedResource() }
        }

        let rootDir = baseURL.appendingPathComponent("Best Move Recommendations", isDirectory: true)
        let matchDir = rootDir.appendingPathComponent(report.matchSubfolderName, isDirectory: true)
        try FileManager.default.createDirectory(at: matchDir, withIntermediateDirectories: true)

        let targetURL = matchDir.appendingPathComponent(report.filename)
        try report.markdown.write(to: targetURL, atomically: true, encoding: .utf8)
        lastSavedBestMoveURL = targetURL
        bestMoveFolderStatusMessage = "Auto-saved \(report.filename)"
        return targetURL
    }

    public func revealBestMoveFolderInFinder() {
        let baseURL = effectiveBestMoveBaseURL
        let needsScope = (customBestMoveFolderURL != nil) || isUsingCustomFolder
        let scoped = needsScope ? baseURL.startAccessingSecurityScopedResource() : false
        defer {
            if scoped { baseURL.stopAccessingSecurityScopedResource() }
        }
        try? FileManager.default.createDirectory(at: bestMoveRecommendationsRootURL, withIntermediateDirectories: true)
        if let lastFile = lastSavedBestMoveURL, FileManager.default.fileExists(atPath: lastFile.path) {
            NSWorkspace.shared.activateFileViewerSelecting([lastFile])
        } else {
            NSWorkspace.shared.open(bestMoveRecommendationsRootURL)
        }
    }

    private func restoreBestMoveBookmarkIfAvailable() {
        guard let data = UserDefaults.standard.data(forKey: Self.bestMoveBookmarkKey) else { return }
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: .withSecurityScope,
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else {
            return
        }
        customBestMoveFolderURL = url
        if isStale {
            let scoped = url.startAccessingSecurityScopedResource()
            defer {
                if scoped { url.stopAccessingSecurityScopedResource() }
            }
            if scoped,
               let refreshed = try? url.bookmarkData(
                options: .withSecurityScope,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
               ) {
                UserDefaults.standard.set(refreshed, forKey: Self.bestMoveBookmarkKey)
            }
        }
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
            folderStatusMessage = "Saved folder permission expired; please re-select your report folder."
            return
        }
        activeFolderURL = url
        isUsingCustomFolder = true
        if isStale {
            let scoped = url.startAccessingSecurityScopedResource()
            defer {
                if scoped { url.stopAccessingSecurityScopedResource() }
            }
            if scoped,
               let refreshed = try? url.bookmarkData(
                options: .withSecurityScope,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
               ) {
                UserDefaults.standard.set(refreshed, forKey: Self.bookmarkKey)
            } else {
                folderStatusMessage = "Saved folder permission expired; please re-select your report folder."
            }
        }
    }
}
