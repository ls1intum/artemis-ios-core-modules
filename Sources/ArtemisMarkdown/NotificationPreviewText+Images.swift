//
//  NotificationPreviewText+Images.swift
//  ArtemisCore
//

import Foundation

extension NotificationPreviewText {

    /// An inline image `![alt](destination "title")`. Brackets in the alt text may be nested when balanced. The
    /// destination is either `<…>` or a run without spaces whose parentheses are balanced; the optional title is
    /// quoted with `"`, `'` or `(…)`, and its content does not affect the destination. Escaped characters do not count.
    static func image(in characters: [Character], at start: Int) -> (label: String, end: Int)? {
        let limit = min(characters.count, start + maximumReferenceLength)
        guard start + 1 < limit, characters[start + 1] == "[",
              let altEnd = closingDelimiter(open: "[", close: "]", in: characters, from: start + 1, before: limit),
              altEnd + 1 < limit, characters[altEnd + 1] == "(" else {
            return nil
        }
        var index = skippingSpaces(in: characters, from: altEnd + 2, before: limit)
        guard let destinationEnd = destinationEnd(in: characters, from: index, before: limit) else {
            return nil
        }
        index = skippingSpaces(in: characters, from: destinationEnd, before: limit)
        if index < limit, index > destinationEnd, let titleEnd = titleEnd(in: characters, from: index, before: limit) {
            index = skippingSpaces(in: characters, from: titleEnd, before: limit)
        }
        guard index < limit, characters[index] == ")" else {
            return nil
        }
        return (imagePlaceholder, index + 1)
    }

    /// The index after the link destination starting at `start`.
    private static func destinationEnd(in characters: [Character], from start: Int, before limit: Int) -> Int? {
        if start < limit, characters[start] == "<" {
            guard let close = (start + 1..<limit).first(where: { characters[$0] == ">" && !isEscaped(characters, at: $0) }),
                  !characters[start..<close].contains("\n") else {
                return nil
            }
            return close + 1
        }
        var depth = 0
        var index = start
        while index < limit {
            let character = characters[index]
            if character == " " || character == "\t" || character == "\n" {
                break
            }
            if !isEscaped(characters, at: index) {
                if character == "(" {
                    depth += 1
                } else if character == ")" {
                    if depth == 0 {
                        break
                    }
                    depth -= 1
                }
            }
            index += 1
        }
        return depth == 0 ? index : nil
    }

    /// The index after a link title starting at `start`, quoted with `"`, `'` or parentheses.
    private static func titleEnd(in characters: [Character], from start: Int, before limit: Int) -> Int? {
        let closing: Character
        switch characters[start] {
        case "\"":
            closing = "\""
        case "'":
            closing = "'"
        case "(":
            closing = ")"
        default:
            return nil
        }
        guard let close = (start + 1..<limit).first(where: { characters[$0] == closing && !isEscaped(characters, at: $0) }) else {
            return nil
        }
        return close + 1
    }

    private static func skippingSpaces(in characters: [Character], from start: Int, before limit: Int) -> Int {
        var index = start
        while index < limit && (characters[index] == " " || characters[index] == "\t") {
            index += 1
        }
        return index
    }

    /// The index of the delimiter closing the one at `openIndex`. Nested pairs are counted, escaped delimiters are
    /// skipped, and a line break ends the search without a match.
    private static func closingDelimiter(open: Character,
                                         close: Character,
                                         in characters: [Character],
                                         from openIndex: Int,
                                         before limit: Int) -> Int? {
        var depth = 1
        var index = openIndex + 1
        while index < limit {
            let character = characters[index]
            if character == "\n" {
                return nil
            }
            if !isEscaped(characters, at: index) {
                if character == open {
                    depth += 1
                } else if character == close {
                    depth -= 1
                    if depth == 0 {
                        return index
                    }
                }
            }
            index += 1
        }
        return nil
    }
}
