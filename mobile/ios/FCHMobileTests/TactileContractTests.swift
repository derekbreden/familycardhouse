import Foundation
import XCTest

final class TactileContractTests: XCTestCase {
    private func fchMobileRoot(filePath: StaticString = #filePath) -> URL {
        URL(fileURLWithPath: "\(filePath)")
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("FCHMobile", isDirectory: true)
    }

    private func swiftFiles(under directory: URL) throws -> [URL] {
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDir)
        XCTAssertTrue(exists && isDir.boolValue, "Expected directory at \(directory.path)")
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: nil
        ) else {
            XCTFail("Unable to enumerate \(directory.path)")
            return []
        }

        var files: [URL] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            files.append(url)
        }
        files.sort { $0.path < $1.path }
        XCTAssertFalse(files.isEmpty, "Expected Swift source files under \(directory.path)")
        return files
    }

    /// Strips Swift `//` and nested `/* ... */` comments while preserving newlines so line numbers stay exact.
    private func stripSwiftComments(_ source: String) -> String {
        let chars = Array(source.unicodeScalars)
        var out: [UnicodeScalar] = []
        out.reserveCapacity(chars.count)

        var i = 0
        var blockDepth = 0
        var inSingleLineString = false
        var inMultiLineString = false

        while i < chars.count {
            let c = chars[i]
            let next: UnicodeScalar? = (i + 1 < chars.count) ? chars[i + 1] : nil
            let next2: UnicodeScalar? = (i + 2 < chars.count) ? chars[i + 2] : nil

            if blockDepth > 0 {
                if c == "/" && next == "*" {
                    blockDepth += 1
                    out.append(" ")
                    out.append(" ")
                    i += 2
                } else if c == "*" && next == "/" {
                    blockDepth -= 1
                    out.append(" ")
                    out.append(" ")
                    i += 2
                } else {
                    out.append(c == "\n" ? "\n" : " ")
                    i += 1
                }
                continue
            }

            if inMultiLineString {
                if c == "\\" && next != nil {
                    out.append(c)
                    out.append(next!)
                    i += 2
                } else if c == "\"" && next == "\"" && next2 == "\"" {
                    inMultiLineString = false
                    out.append(c)
                    out.append(next!)
                    out.append(next2!)
                    i += 3
                } else {
                    out.append(c)
                    i += 1
                }
                continue
            }

            if inSingleLineString {
                if c == "\\" && next != nil {
                    out.append(c)
                    out.append(next!)
                    i += 2
                } else if c == "\"" {
                    inSingleLineString = false
                    out.append(c)
                    i += 1
                } else {
                    if c == "\n" { inSingleLineString = false }
                    out.append(c)
                    i += 1
                }
                continue
            }

            if c == "/" && next == "/" {
                while i < chars.count && chars[i] != "\n" {
                    i += 1
                }
                continue
            }

            if c == "/" && next == "*" {
                blockDepth = 1
                out.append(" ")
                out.append(" ")
                i += 2
                continue
            }

            if c == "\"" && next == "\"" && next2 == "\"" {
                inMultiLineString = true
                out.append(c)
                out.append(next!)
                out.append(next2!)
                i += 3
                continue
            }

            if c == "\"" {
                inSingleLineString = true
                out.append(c)
                i += 1
                continue
            }

            out.append(c)
            i += 1
        }

        return String(String.UnicodeScalarView(out))
    }

    private func matchingLines(in file: URL, relativeTo root: URL, pattern: String) throws -> [String] {
        let source = try String(contentsOf: file, encoding: .utf8)
        let stripped = stripSwiftComments(source)
        let regex = try NSRegularExpression(pattern: pattern)
        let relativePath = file.path.replacingOccurrences(of: root.path + "/", with: "")

        var hits: [String] = []
        let lines = stripped.components(separatedBy: "\n")
        for (index, line) in lines.enumerated() {
            let range = NSRange(line.startIndex..., in: line)
            if regex.firstMatch(in: line, range: range) != nil {
                hits.append("  FCHMobile/\(relativePath):\(index + 1)  \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
        return hits
    }

    private func definesButtonStyle(_ name: String, in source: String) throws -> Bool {
        let stripped = stripSwiftComments(source)
        let escaped = NSRegularExpression.escapedPattern(for: name)
        let directPattern = "\\bstruct\\s+\(escaped)\\b[^{]*:\\s*[^{]*\\bButtonStyle\\b"
        let structPattern = "\\bstruct\\s+\(escaped)\\b"
        let extensionPattern = "\\bextension\\s+\(escaped)\\b[^{]*:\\s*[^{]*\\bButtonStyle\\b"

        let directRegex = try NSRegularExpression(pattern: directPattern, options: [.dotMatchesLineSeparators])
        let fullRange = NSRange(stripped.startIndex..., in: stripped)
        if directRegex.firstMatch(in: stripped, range: fullRange) != nil {
            return true
        }

        let structRegex = try NSRegularExpression(pattern: structPattern)
        let extensionRegex = try NSRegularExpression(pattern: extensionPattern, options: [.dotMatchesLineSeparators])
        return structRegex.firstMatch(in: stripped, range: fullRange) != nil
            && extensionRegex.firstMatch(in: stripped, range: fullRange) != nil
    }

    func testZeroPlainButtonStyleAcrossViewsAndDesign() throws {
        let root = fchMobileRoot()
        let targets = [
            root.appendingPathComponent("Views", isDirectory: true),
            root.appendingPathComponent("Design", isDirectory: true),
        ]

        var violations: [String] = []
        for dir in targets {
            for file in try swiftFiles(under: dir) {
                violations += try matchingLines(
                    in: file,
                    relativeTo: root,
                    pattern: #"\.buttonStyle\(\s*(?:\.plain|PlainButtonStyle\(\))\s*\)"#
                )
            }
        }

        XCTAssertTrue(
            violations.isEmpty,
            "Found \(violations.count) banned .buttonStyle(.plain) occurrence(s) in Views/ or Design/:\n\(violations.joined(separator: "\n"))"
        )
    }

    func testZeroLegacyTactileCardButtonStyleAcrossFCHMobile() throws {
        let root = fchMobileRoot()
        var violations: [String] = []
        for file in try swiftFiles(under: root) {
            violations += try matchingLines(
                in: file,
                relativeTo: root,
                pattern: #"\bTactileCardButtonStyle\b"#
            )
        }

        XCTAssertTrue(
            violations.isEmpty,
            "Found \(violations.count) banned TactileCardButtonStyle occurrence(s) in FCHMobile/:\n\(violations.joined(separator: "\n"))"
        )
    }

    func testBespokeTactileButtonStylesAreDefinedInDesignSystem() throws {
        let designDir = fchMobileRoot().appendingPathComponent("Design", isDirectory: true)
        let housePalette = try String(
            contentsOf: designDir.appendingPathComponent("HousePalette.swift"),
            encoding: .utf8
        )
        let roomStyle = try String(
            contentsOf: designDir.appendingPathComponent("RoomStyle.swift"),
            encoding: .utf8
        )

        for style in ["DirectTableButtonStyle", "TableControlButtonStyle", "FeltChromePressStyle"] {
            XCTAssertTrue(
                try definesButtonStyle(style, in: housePalette),
                "HousePalette.swift must define \(style): ButtonStyle"
            )
        }

        for style in ["RoomRowPressStyle", "RoomChoicePressStyle"] {
            XCTAssertTrue(
                try definesButtonStyle(style, in: roomStyle),
                "RoomStyle.swift must define \(style): ButtonStyle"
            )
        }
    }
}
