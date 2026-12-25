import SwiftUI

/// Renders Markdown into clean, high-contrast monochrome SwiftUI blocks (headings, bullets,
/// inline bold/italic/code, horizontal dividers, and structured tables) while hiding raw
/// Markdown syntax without altering the underlying `.md` file.
public struct RenderedMarkdownView: View {
    @Environment(\.colorScheme) private var colorScheme
    public let markdown: String

    public init(markdown: String) {
        self.markdown = markdown
    }

    public var body: some View {
        let palette = MonochromeColors(isDark: colorScheme == .dark)
        let blocks = MarkdownBlockParser.parse(markdown)

        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .heading(let level, let text):
                    inlineMarkdownText(text)
                        .font(.system(size: headingFontSize(for: level), weight: .bold))
                        .foregroundStyle(palette.primaryText)
                        .padding(.top, level == 1 ? 2 : 8)

                case .divider:
                    Divider()
                        .overlay(palette.border)
                        .padding(.vertical, 4)

                case .bullet(let indent, let text):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(palette.primaryText)
                        inlineMarkdownText(text)
                            .font(.system(size: 13))
                            .foregroundStyle(palette.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, CGFloat(indent) * 14)

                case .numbered(let number, let text):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(number).")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(palette.primaryText)
                        inlineMarkdownText(text)
                            .font(.system(size: 13))
                            .foregroundStyle(palette.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                case .paragraph(let text):
                    inlineMarkdownText(text)
                        .font(.system(size: 13))
                        .foregroundStyle(palette.primaryText)
                        .fixedSize(horizontal: false, vertical: true)

                case .table(let headers, let rows):
                    renderedTable(headers: headers, rows: rows, palette: palette)
                }
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func headingFontSize(for level: Int) -> CGFloat {
        switch level {
        case 1: return 22
        case 2: return 17
        default: return 14
        }
    }

    private func inlineMarkdownText(_ raw: String) -> Text {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if var attributed = try? AttributedString(markdown: raw, options: options) {
            // Strip clickable link targets from untrusted AI/synced Markdown while keeping readable label text
            for run in attributed.runs where run.link != nil {
                attributed[run.range].link = nil
            }
            return Text(attributed)
        }
        return Text(raw)
    }

    @ViewBuilder
    private func renderedTable(headers: [String], rows: [[String]], palette: MonochromeColors) -> some View {
        ScrollView(.horizontal, showsIndicators: true) {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(headers.enumerated()), id: \.offset) { _, header in
                        inlineMarkdownText(header)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(palette.primaryText)
                            .padding(.vertical, 8)
                    }
                }

                Divider()
                    .overlay(palette.border)
                    .gridCellUnsizedAxes(.horizontal)

                ForEach(Array(rows.enumerated()), id: \.offset) { rowIdx, row in
                    GridRow {
                        ForEach(0..<headers.count, id: \.self) { colIdx in
                            let cell = colIdx < row.count ? row[colIdx] : ""
                            inlineMarkdownText(cell)
                                .font(.system(size: 12))
                                .foregroundStyle(palette.primaryText)
                                .padding(.vertical, 6)
                        }
                    }

                    if rowIdx < rows.count - 1 {
                        Divider()
                            .overlay(palette.border.opacity(0.35))
                            .gridCellUnsizedAxes(.horizontal)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1.2)
        )
    }
}

private enum MarkdownBlock {
    case heading(level: Int, text: String)
    case divider
    case bullet(indent: Int, text: String)
    case numbered(number: String, text: String)
    case paragraph(text: String)
    case table(headers: [String], rows: [[String]])
}

private enum MarkdownBlockParser {
    static func parse(_ markdown: String) -> [MarkdownBlock] {
        let lines = markdown.components(separatedBy: .newlines)
        var blocks: [MarkdownBlock] = []
        var i = 0

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                i += 1
                continue
            }

            // Horizontal divider
            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                blocks.append(.divider)
                i += 1
                continue
            }

            // Markdown table (header row followed by separator row `| --- | ... |`)
            if trimmed.hasPrefix("|"),
               i + 1 < lines.count,
               isTableSeparatorRow(lines[i + 1]) {
                let headers = parseTableCells(trimmed)
                var rows: [[String]] = []
                i += 2
                while i < lines.count {
                    let rowTrimmed = lines[i].trimmingCharacters(in: .whitespaces)
                    guard rowTrimmed.hasPrefix("|") else { break }
                    rows.append(parseTableCells(rowTrimmed))
                    i += 1
                }
                blocks.append(.table(headers: headers, rows: rows))
                continue
            }

            // Headings (#, ##, ###)
            if trimmed.hasPrefix("### ") {
                blocks.append(.heading(level: 3, text: String(trimmed.dropFirst(4))))
                i += 1
                continue
            }
            if trimmed.hasPrefix("## ") {
                blocks.append(.heading(level: 2, text: String(trimmed.dropFirst(3))))
                i += 1
                continue
            }
            if trimmed.hasPrefix("# ") {
                blocks.append(.heading(level: 1, text: String(trimmed.dropFirst(2))))
                i += 1
                continue
            }

            // Bullets (- or *)
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                let leadingSpaces = line.prefix(while: { $0 == " " }).count
                let indent = leadingSpaces / 2
                var text = String(trimmed.dropFirst(2))
                // Merge indented continuation lines into the bullet item
                while i + 1 < lines.count {
                    let nextRaw = lines[i + 1]
                    let nextTrim = nextRaw.trimmingCharacters(in: .whitespaces)
                    if nextTrim.isEmpty
                        || nextTrim.hasPrefix("#")
                        || nextTrim.hasPrefix("- ")
                        || nextTrim.hasPrefix("* ")
                        || nextTrim.hasPrefix("|")
                        || nextTrim == "---"
                        || parseNumberedPrefix(nextTrim) != nil {
                        break
                    }
                    text += " " + nextTrim
                    i += 1
                }
                blocks.append(.bullet(indent: indent, text: text))
                i += 1
                continue
            }

            // Numbered list item (e.g. `1. ...`)
            if let (num, rest) = parseNumberedPrefix(trimmed) {
                blocks.append(.numbered(number: num, text: rest))
                i += 1
                continue
            }

            // Regular paragraph (merge consecutive plain lines)
            var para = trimmed
            while i + 1 < lines.count {
                let nextTrim = lines[i + 1].trimmingCharacters(in: .whitespaces)
                if nextTrim.isEmpty
                    || nextTrim.hasPrefix("#")
                    || nextTrim.hasPrefix("- ")
                    || nextTrim.hasPrefix("* ")
                    || nextTrim.hasPrefix("|")
                    || nextTrim == "---"
                    || parseNumberedPrefix(nextTrim) != nil {
                    break
                }
                para += " " + nextTrim
                i += 1
            }
            blocks.append(.paragraph(text: para))
            i += 1
        }

        return blocks
    }

    private static func isTableSeparatorRow(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("|") else { return false }
        let stripped = trimmed.replacingOccurrences(of: "[|\\s:\\-]", with: "", options: .regularExpression)
        return stripped.isEmpty && trimmed.contains("-")
    }

    private static func parseTableCells(_ line: String) -> [String] {
        var inner = line.trimmingCharacters(in: .whitespaces)
        if inner.hasPrefix("|") { inner.removeFirst() }
        if inner.hasSuffix("|") { inner.removeLast() }
        return inner.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func parseNumberedPrefix(_ trimmed: String) -> (String, String)? {
        guard let dotIdx = trimmed.firstIndex(of: "."),
              dotIdx > trimmed.startIndex else { return nil }
        let numPart = String(trimmed[..<dotIdx])
        guard numPart.allSatisfy(\.isNumber) else { return nil }
        let afterDot = trimmed.index(after: dotIdx)
        guard afterDot < trimmed.endIndex, trimmed[afterDot] == " " else { return nil }
        let rest = String(trimmed[trimmed.index(after: afterDot)...])
        return (numPart, rest)
    }
}
