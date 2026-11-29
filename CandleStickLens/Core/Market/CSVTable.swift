import Foundation

/// A small CSV file — a screener export or the names file — read into memory.
///
/// Built for files saved by Excel, Google Sheets or pandas: UTF-8 with or without a BOM, UTF-16, or Windows-1252
/// text; `,` `;` or tab delimiters (detected from the header, or an Excel `sep=` line); CRLF, LF or CR line ends;
/// RFC 4180 quoting (`"Larsen, Toubro"`, `""` for a quote). Columns are looked up by name, ignoring case, spaces and
/// punctuation. Not for `daily_bars.csv` — `DailyBarsParser` streams that one.
nonisolated struct CSVTable: Sendable, Equatable {
    var header: [String]
    /// Data rows, blank rows removed. A row may be shorter or longer than the header.
    var rows: [[String]]

    /// Column-name key: lowercased letters and digits only. `"Lower line"` → `"lowerline"`, `"P/B"` → `"pb"`.
    static func key(_ name: String) -> String {
        String(name.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    /// Index of the first column whose key matches one of `names` (given as keys, in order of preference).
    func column(_ names: [String]) -> Int? {
        let keys = header.map(Self.key)
        for name in names {
            if let index = keys.firstIndex(of: name) { return index }
        }
        return nil
    }

    /// The trimmed cell, or `nil` when the column is missing or the cell is empty.
    static func cell(_ row: [String], _ column: Int?) -> String? {
        guard let column, column < row.count else { return nil }
        let value = row[column].trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    /// A number cell: `"1,038.50"`, `"₹1,047"`, `" 50.26 "`. `nil` for empty or non-numeric cells.
    static func number(_ row: [String], _ column: Int?) -> Double? {
        guard let text = cell(row, column) else { return nil }
        let cleaned = text.filter { !$0.isWhitespace && $0 != "," && $0 != "₹" }
        guard let value = Double(cleaned), value.isFinite else { return nil }
        return value
    }

    // MARK: Parsing

    /// Decodes and parses `data`; `nil` when the bytes are not text in any supported encoding.
    static func parse(_ data: Data) -> CSVTable? {
        decodeText(data).map { parse(text: $0) }
    }

    /// UTF-8 (BOM stripped), UTF-16 with a BOM, else Windows-1252 — Excel's "CSV (Comma delimited)" on Windows.
    static func decodeText(_ data: Data) -> String? {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) { return String(data: data.dropFirst(3), encoding: .utf8) }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
    }

    static func parse(text: String) -> CSVTable {
        var scalars = Array(text.unicodeScalars)
        if scalars.first == "\u{FEFF}" { scalars.removeFirst() }

        // Excel may write `sep=;` as the first line to name the delimiter.
        var delimiter: Unicode.Scalar = ","
        let firstLineEnd = scalars.firstIndex { $0 == "\n" || $0 == "\r" } ?? scalars.endIndex
        let firstLine = String(String.UnicodeScalarView(scalars[..<firstLineEnd]))
        if firstLine.lowercased().hasPrefix("sep="), let named = firstLine.unicodeScalars.dropFirst(4).first {
            delimiter = named
            scalars.removeSubrange(..<min(firstLineEnd + 1, scalars.endIndex))
            if scalars.first == "\n" { scalars.removeFirst() }
        } else {
            delimiter = detectDelimiter(firstLine)
        }

        let records = records(scalars, delimiter: delimiter)
            .filter { row in row.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
        guard let header = records.first else { return CSVTable(header: [], rows: []) }
        return CSVTable(
            header: header.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) },
            rows: Array(records.dropFirst())
        )
    }

    /// The most frequent of `,` `;` and tab in the header line; `,` on a tie.
    private static func detectDelimiter(_ line: String) -> Unicode.Scalar {
        let candidates: [Unicode.Scalar] = [",", ";", "\t"]
        let counts = candidates.map { candidate in line.unicodeScalars.filter { $0 == candidate }.count }
        guard let best = counts.indices.max(by: { counts[$0] < counts[$1] }), counts[best] > counts[0] else {
            return ","
        }
        return candidates[best]
    }

    private static func records(_ scalars: [Unicode.Scalar], delimiter: Unicode.Scalar) -> [[String]] {
        var records: [[String]] = []
        var record: [String] = []
        var field = String.UnicodeScalarView()
        var inQuotes = false
        var index = scalars.startIndex

        func endField() {
            record.append(String(field))
            field = String.UnicodeScalarView()
        }

        while index < scalars.endIndex {
            let scalar = scalars[index]
            index += 1
            if inQuotes {
                if scalar == "\"" {
                    if index < scalars.endIndex, scalars[index] == "\"" {
                        field.append("\"")
                        index += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(scalar)
                }
                continue
            }
            switch scalar {
            case "\"" where field.isEmpty:
                inQuotes = true
            case delimiter:
                endField()
            case "\r", "\n":
                endField()
                records.append(record)
                record = []
                if scalar == "\r", index < scalars.endIndex, scalars[index] == "\n" { index += 1 }
            default:
                field.append(scalar)
            }
        }
        if !field.isEmpty || !record.isEmpty {
            endField()
            records.append(record)
        }
        return records
    }
}
