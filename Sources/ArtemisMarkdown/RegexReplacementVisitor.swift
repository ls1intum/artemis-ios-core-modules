//
//  RegexReplacementVisitor.swift
//
//
//  Created by Nityananda Zbil on 19.10.23.
//

import Common
import Foundation
import UserStore

struct RegexReplacementVisitor<Output> {
    let regex: Regex<Output>
    /// The tags around the references of this visitor. Empty for patterns without tags.
    var delimiters: [ReferenceDelimiters] = []
    let replacement: @Sendable (Regex<Output>.Match) -> String

    func visit(input: inout String) {
        guard !delimiters.isEmpty else {
            input.replace(regex, with: replacement)
            return
        }
        // Matching the whole message retries the pattern from every opening tag, and its lazy groups scan to the end
        // of the line on each try. Crafted messages froze the app for minutes that way. A candidate ends at its only
        // closing tag, so the pattern scans each candidate once.
        var output = ""
        var copied = input.startIndex
        for candidate in ReferenceDelimiters.candidates(in: input, delimiters: delimiters) {
            output += input[copied..<candidate.lowerBound]
            if let match = input[candidate].wholeMatch(of: regex) {
                output += replacement(match)
            } else {
                output += input[candidate]
            }
            copied = candidate.upperBound
        }
        output += input[copied...]
        input = output
    }
}

// A `Regex` is immutable once built and a visitor never changes it, but the standard library does not mark it `Sendable`.
extension RegexReplacementVisitor: @unchecked Sendable {}

enum RegexReplacementVisitors {

    /// Replaces the institution of the signed-in user, so that tests do not depend on the keychain.
    @TaskLocal static var baseURLOverride: URL?

    private static var institutionBaseURL: URL? {
        baseURLOverride ?? UserSessionFactory.shared.institution?.baseURL
    }

    // (?<ATTACHMENT>\[attachment].*?\[\/attachment])
    static let attachments = RegexReplacementVisitor(
        regex: #/\[attachment\](?<name>.*?)\((?<path>lecture/\d+/.*?)\)\[/attachment\]/#,
        delimiters: [.tag("attachment")]
    ) { match in
        "![\(String(localized: .markdownAttachment))](local://fa-file) [\(match.name)](mention://attachment/\(match.path))"
    }

    // (?<ATTACHMENT_UNITS>\[lecture-unit].*?\[\/lecture-unit])
    static let attachmentUnits = RegexReplacementVisitor(
        regex: #/\[lecture-unit\](?<name>.*?)\((?<path>attachment-unit/\d+/.*?)\)\[/lecture-unit\]/#,
        delimiters: [.tag("lecture-unit")]
    ) { match in
        "![\(String(localized: .markdownLectureUnit))](local://fa-file) [\(match.name)](mention://lecture-unit/\(match.path))"
    }

    // (?<CHANNEL>\[channel].*?\[\/channel])
    static let channels = RegexReplacementVisitor(
        regex: #/\[channel\](?<name>.*?)\((?<id>.*?)\)\[/channel\]/#,
        delimiters: [.tag("channel")]
    ) { match in
        "[#\(match.name)](mention://channel/\(match.id))"
    }

    // (?<PROGRAMMING>\[programming].*?\[\/programming])|
    // (?<MODELING>\[modeling].*?\[\/modeling])|
    // (?<QUIZ>\[quiz].*?\[\/quiz])|
    // (?<TEXT>\[text].*?\[\/text])|
    // (?<FILE_UPLOAD>\[file-upload].*?\[\/file-upload])
    static let exercises = RegexReplacementVisitor(
        regex: #/\[(?<start>[\w-]*?)\](?<name>.*?)\((?<path>/courses/\d+/exercises/\d+)\)\[/(?<stop>[\w-]*?)\]/#,
        delimiters: Exercise.allCases.map { .tag($0.rawValue) }
    ) { match in
        guard match.start == match.stop,
              let exercise = Exercise.allCases.first(where: { $0.rawValue == match.start }),
              let baseURL = RegexReplacementVisitors.institutionBaseURL,
              let url = URL(string: String(match.path), relativeTo: baseURL) else {
            return String(match.0)
        }
        return "![\(exercise.title)](local://\(exercise.icon)) [\(match.name)](mention://exercise/\(url.lastPathComponent))"
    }

    static let ins = RegexReplacementVisitor(
        regex: #/<ins>(?<ins>.*?)</ins>/#,
        delimiters: [ReferenceDelimiters(opening: "<ins>", closing: "</ins>")]
    ) { match in
        String(match.ins)
    }

    // (?<LECTURE>\[lecture].*?\[\/lecture])
    static let lectures = RegexReplacementVisitor(
        regex: #/\[lecture\](?<name>.*?)\((?<path>/courses/\d+/lectures/\d+)\)\[/lecture\]/#,
        delimiters: [.tag("lecture")]
    ) { match in
        guard let baseURL = RegexReplacementVisitors.institutionBaseURL,
              let url = URL(string: String(match.path), relativeTo: baseURL) else {
            return String(match.0)
        }
        return "![\(String(localized: .markdownLecture))](local://fa-chalkboard-user) [\(match.name)](mention://lecture/\(url.lastPathComponent))"
    }

    // (?<USER>\[user].*?\[\/user])
    static let members = RegexReplacementVisitor(
        regex: #/\[user\](?<name>.*?)\((?<login>.*?)\)\[/user\]/#,
        delimiters: [.tag("user")]
    ) { match in
        "[@\(match.name)](mention://member/\(match.login))"
    }

    // (?<POST>#\d+). Markdown shows a backslash-escaped `\#` as written, so it stays.
    static let messages = RegexReplacementVisitor(regex: #/(?<escape>\\?)\#(?<id>\d+)/#) { match in
        guard match.escape.isEmpty else { return String(match.output.0) }
        return "![\(String(localized: .markdownMessage))](local://fa-message) [#\(match.id)](mention://message/\(match.id))"
    }

    // (?<FAQ>\[faq].*?\[\/faq]
    static let faqs = RegexReplacementVisitor(
        regex: #/\[faq\](?<name>.*?)\((?<path>/courses/\d+/faq\?faqId=\d+)\)\[/faq\]/#,
        delimiters: [.tag("faq")]
    ) { match in
        guard let baseURL = RegexReplacementVisitors.institutionBaseURL,
              let url = URL(string: String(match.path), relativeTo: baseURL) else {
            return String(match.0)
        }
        return "![\(String(localized: .markdownFAQ))](local://fa-question) [\(match.name)](mention://faq/\(url.query() ?? ""))"
    }

    // (?<SLIDE>\[slide].*?\[\/slide])
    static let slidesLegacy = RegexReplacementVisitor(
        regex: #/\[slide\](?<name>.*?)\((?<path>attachment-unit/\d+/slide/\d+)\)\[/slide\]/#,
        delimiters: [.tag("slide")]
    ) { match in
        "![\(String(localized: .markdownSlide))](local://fa-file) [\(match.name)](mention://slide/\(match.path))"
    }

    static let slides = RegexReplacementVisitor(
        regex: #/\[slide\](?<name>.*?)\(\#(?<path>\d+)\)\[/slide\]/#,
        delimiters: [.tag("slide")]
    ) { match in
        "![\(match.name)](/api/core/files/slides/\(match.path))"
    }

    static func visitAll(input: inout String) {
        for visit in [
            attachments.visit(input:),
            attachmentUnits.visit(input:),
            channels.visit(input:),
            exercises.visit(input:),
            ins.visit(input:),
            lectures.visit(input:),
            members.visit(input:),
            slides.visit(input:),
            messages.visit(input:),
            slidesLegacy.visit(input:),
            faqs.visit(input:)
        ] {
            visit(&input)
        }
    }
}

// MARK: - Supporting Types

private enum Exercise: String, CaseIterable {
    case programming
    case quiz
    case text
    case fileUpload = "file-upload"
    case modeling

    var title: String {
        switch self {
        case .programming:
            return String(localized: .markdownProgrammingExercise)
        case .quiz:
            return String(localized: .markdownQuizExercise)
        case .text:
            return String(localized: .markdownTextExercise)
        case .fileUpload:
            return String(localized: .markdownFileUploadExercise)
        case .modeling:
            return String(localized: .markdownModelingExercise)
        }
    }

    var icon: String {
        switch self {
        case .programming:
            return "fa-keyboard"
        case .quiz:
            return "fa-check-double"
        case .fileUpload:
            return "fa-file-upload"
        case .text:
            return "fa-font"
        case .modeling:
            return "fa-diagram-project"
        }
    }
}
