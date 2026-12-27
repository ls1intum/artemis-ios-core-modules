//
//  String+NotificationPreview.swift
//  ArtemisCore
//

import Foundation

public extension String {
    /**
     Turns the Markdown source of a message into the plain text shown in notifications.

     Formatting, link syntax, block markers and backslash escapes are removed, list items get a bullet or their
     number, Artemis references become their readable label (`@Name` for users, `#name` for channels), images become
     a placeholder, and code keeps its content.
     */
    func notificationPreviewText() -> String {
        NotificationPreviewText.make(from: self)
    }
}

enum NotificationPreviewText {

    /// A piece of source replaced before parsing, shown as `label` in text and as `source` inside code.
    private struct Replacement {
        let source: String
        let label: String
    }

    /// Two characters that do not occur in the source and mark a replacement as `start` + index + `end`.
    private struct Markers {
        let start: Character
        let end: Character

        init(avoiding source: String) {
            // Numeric character references are decoded by the parser, so their characters count as used too.
            var used = Set(source.unicodeScalars)
            for match in source.matches(of: #/&#(?:[xX](?<hex>[0-9A-Fa-f]{1,8})|(?<decimal>[0-9]{1,10}));/#) {
                let value = match.hex.flatMap { UInt32($0, radix: 16) } ?? match.decimal.flatMap { UInt32($0) }
                if let scalar = value.flatMap(Unicode.Scalar.init) {
                    used.insert(scalar)
                }
            }
            var free = (0xE000...0xF8FF).lazy.compactMap(Unicode.Scalar.init).filter { !used.contains($0) }.makeIterator()
            start = Character(free.next() ?? "\u{E000}")
            end = Character(free.next() ?? "\u{E001}")
        }
    }

    private struct Block {
        let identity: Int
        var text: String
    }

    static var imagePlaceholder: String { String(localized: .notificationPreviewImage) }

    /// Reference tags whose content has the form `label(payload)`, with the prefix shown before the label.
    private static let referencePrefixes: [String: String] = [
        "user": "@",
        "channel": "#",
        "attachment": "",
        "lecture-unit": "",
        "lecture": "",
        "programming": "",
        "modeling": "",
        "quiz": "",
        "text": "",
        "file-upload": "",
        "slide": "",
        "faq": ""
    ]

    /// Bounds the search for a closing tag so that many unclosed tags cannot make the scan quadratic.
    static let maximumReferenceLength = 1000
    private static let maximumTagLength = 16

    static func make(from source: String) -> String {
        let markers = Markers(avoiding: source)
        var replacements: [Replacement] = []
        let prepared = replacingReferencesAndImages(in: source, markers: markers, storingIn: &replacements)

        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: false,
            interpretedSyntax: .full,
            failurePolicy: .returnPartiallyParsedIfPossible)
        guard let attributed = try? AttributedString(markdown: prepared, options: options) else {
            return restoring(prepared, from: replacements, markers: markers, inCode: false)
        }

        var blocks: [Block] = []
        var prefixedListItems: Set<Int> = []
        for run in attributed.runs {
            let components = run.presentationIntent?.components ?? []
            if isThematicBreak(components) {
                continue
            }
            let identity = components.first?.identity ?? -1
            if blocks.last?.identity != identity {
                blocks.append(Block(identity: identity, text: listPrefix(in: components, prefixedListItems: &prefixedListItems)))
            }

            // Images in reference style (`![a][ref]`) are only recognisable after parsing.
            if run.imageURL != nil {
                blocks[blocks.count - 1].text += imagePlaceholder
                continue
            }

            let inline = run.inlinePresentationIntent ?? []
            if inline.contains(.softBreak) || inline.contains(.lineBreak) {
                blocks[blocks.count - 1].text += "\n"
                continue
            }

            let inCode = inline.contains(.code) || isCodeBlock(components)
            var text = String(attributed[run.range].characters)
            if !inCode {
                text = text.replacing("<ins>", with: "").replacing("</ins>", with: "")
            }
            text = restoring(text, from: replacements, markers: markers, inCode: inCode)
            if isCodeBlock(components) && text.hasSuffix("\n") {
                text.removeLast()
            }
            blocks[blocks.count - 1].text += text
        }

        return blocks.map(\.text)
            .joined(separator: "\n")
            .trimmingCharacters(in: .newlines)
    }

    // MARK: - Blocks

    private static func isThematicBreak(_ components: [PresentationIntent.IntentType]) -> Bool {
        if case .thematicBreak = components.first?.kind {
            return true
        }
        return false
    }

    private static func isCodeBlock(_ components: [PresentationIntent.IntentType]) -> Bool {
        components.contains { component in
            if case .codeBlock = component.kind {
                return true
            }
            return false
        }
    }

    /// The bullet or number of a list item, written only once, at the start of the item's first block.
    private static func listPrefix(in components: [PresentationIntent.IntentType], prefixedListItems: inout Set<Int>) -> String {
        guard let index = components.firstIndex(where: { component in
            if case .listItem = component.kind {
                return true
            }
            return false
        }), case .listItem(let ordinal) = components[index].kind,
              prefixedListItems.insert(components[index].identity).inserted else {
            return ""
        }
        let isOrdered = components.dropFirst(index + 1).first.map { component in
            if case .orderedList = component.kind {
                return true
            }
            return false
        } ?? false
        return isOrdered ? "\(ordinal). " : "• "
    }

    // MARK: - References and images

    /// Replaces Artemis references `[tag]label(payload)[/tag]` and inline images `![alt](url)` by markers, so the
    /// Markdown parser leaves them alone and code keeps its literal source. The payload of a reference is the last
    /// balanced parenthesised group; escaped characters do not count.
    private static func replacingReferencesAndImages(in text: String,
                                                     markers: Markers,
                                                     storingIn replacements: inout [Replacement]) -> String {
        let characters = Array(text)
        let closingTags = closingTagPositions(in: characters)
        var result = ""
        var index = 0
        while index < characters.count {
            var found: (label: String, end: Int)?
            if characters[index] == "[", !isEscaped(characters, at: index) {
                found = reference(in: characters, at: index, closingTags: closingTags)
            } else if characters[index] == "!", !isEscaped(characters, at: index) {
                found = image(in: characters, at: index)
            }
            guard let found else {
                result.append(characters[index])
                index += 1
                continue
            }
            replacements.append(Replacement(source: String(characters[index..<found.end]), label: found.label))
            result.append(markers.start)
            result += String(replacements.count - 1)
            result.append(markers.end)
            index = found.end
        }
        return result
    }

    /// The start index of every closing tag `[/tag]`, per tag, in ascending order. One pass over the text, so that
    /// finding the next closing tag later is a binary search instead of a scan.
    private static func closingTagPositions(in characters: [Character]) -> [String: [Int]] {
        var positions: [String: [Int]] = [:]
        var index = 0
        while index + 2 < characters.count {
            if characters[index] == "[" && characters[index + 1] == "/" {
                let limit = min(characters.count, index + maximumTagLength + 3)
                if let tagEnd = characters[(index + 2)..<limit].firstIndex(of: "]") {
                    let tag = String(characters[(index + 2)..<tagEnd])
                    if referencePrefixes[tag] != nil {
                        positions[tag, default: []].append(index)
                    }
                }
            }
            index += 1
        }
        return positions
    }

    private static func reference(in characters: [Character], at start: Int,
                                  closingTags: [String: [Int]]) -> (label: String, end: Int)? {
        let tagLimit = min(characters.count, start + maximumTagLength + 2)
        guard let tagEnd = characters[start..<tagLimit].firstIndex(of: "]") else {
            return nil
        }
        let tag = String(characters[(start + 1)..<tagEnd])
        guard let prefix = referencePrefixes[tag] else {
            return nil
        }
        let closingTagLength = tag.count + 3
        guard let closingStart = firstPosition(atLeast: tagEnd + 1, in: closingTags[tag] ?? []),
              closingStart - start <= maximumReferenceLength else {
            return nil
        }
        let content = Array(characters[(tagEnd + 1)..<closingStart])
        guard content.last == ")", !isEscaped(content, at: content.count - 1),
              let payloadStart = matchingOpeningParenthesis(in: content), payloadStart > 0,
              payloadStart + 1 < content.count - 1 else {
            return nil
        }
        let label = String(content[..<payloadStart]).trimmingCharacters(in: .whitespaces)
        return (prefix + label, closingStart + closingTagLength)
    }

    private static func matchingOpeningParenthesis(in content: [Character]) -> Int? {
        var depth = 0
        for index in content.indices.reversed() where !isEscaped(content, at: index) {
            if content[index] == ")" {
                depth += 1
            } else if content[index] == "(" {
                depth -= 1
                if depth == 0 {
                    return index
                }
            }
        }
        return nil
    }

    private static func firstPosition(atLeast minimum: Int, in sortedPositions: [Int]) -> Int? {
        var low = 0
        var high = sortedPositions.count
        while low < high {
            let middle = (low + high) / 2
            if sortedPositions[middle] < minimum {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low < sortedPositions.count ? sortedPositions[low] : nil
    }

    /// Puts the label (or, inside code, the original source) back in place of each marker. Marker sequences that
    /// do not name a replacement are kept as they are.
    private static func restoring(_ text: String, from replacements: [Replacement], markers: Markers, inCode: Bool) -> String {
        guard !replacements.isEmpty else {
            return text
        }
        var result = ""
        var number: String?
        for character in text {
            if character == markers.start {
                if let pending = number {
                    result.append(markers.start)
                    result += pending
                }
                number = ""
            } else if character == markers.end, let digits = number {
                if let index = Int(digits), replacements.indices.contains(index) {
                    result += inCode ? replacements[index].source : replacements[index].label
                } else {
                    result.append(markers.start)
                    result += digits
                    result.append(markers.end)
                }
                number = nil
            } else if number != nil {
                number?.append(character)
            } else {
                result.append(character)
            }
        }
        if let pending = number {
            result.append(markers.start)
            result += pending
        }
        return result
    }

    /// A character is escaped when an odd number of backslashes directly precedes it.
    static func isEscaped(_ characters: [Character], at index: Int) -> Bool {
        var backslashes = 0
        var position = index - 1
        while position >= 0 && characters[position] == "\\" {
            backslashes += 1
            position -= 1
        }
        return backslashes % 2 == 1
    }
}
