/// The tags around an Artemis reference, such as `[user]` and `)[/user]`.
struct ReferenceDelimiters {
    let opening: String
    let closing: String

    /// The closing includes the `)` that every tag pattern requires before the closing tag, so that a candidate
    /// contains its closing only at its end.
    static func tag(_ name: String) -> ReferenceDelimiters {
        ReferenceDelimiters(opening: "[\(name)]", closing: ")[/\(name)]")
    }

    /// The ranges from an opening to the first matching closing after it on the same line. Openings inside a range
    /// are ignored, so the ranges are disjoint and found in one pass.
    static func candidates(in input: String, delimiters: [ReferenceDelimiters]) -> [Range<String.Index>] {
        var candidates: [Range<String.Index>] = []
        var pendingStart: String.Index?
        var pendingDelimiters: ReferenceDelimiters?
        var index = input.startIndex
        while index < input.endIndex {
            if input[index].isNewline {
                pendingStart = nil
                pendingDelimiters = nil
            } else if let start = pendingStart, let pending = pendingDelimiters {
                if input[index...].hasPrefix(pending.closing) {
                    let end = input.index(index, offsetBy: pending.closing.count)
                    candidates.append(start..<end)
                    pendingStart = nil
                    pendingDelimiters = nil
                    index = end
                    continue
                }
            } else if let opened = delimiters.first(where: { input[index...].hasPrefix($0.opening) }) {
                pendingStart = index
                pendingDelimiters = opened
                index = input.index(index, offsetBy: opened.opening.count)
                continue
            }
            index = input.index(after: index)
        }
        return candidates
    }
}
