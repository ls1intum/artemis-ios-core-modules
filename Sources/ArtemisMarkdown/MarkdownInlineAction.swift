import Foundation

/// A native button substituted for a Markdown link with the matching destination.
public struct MarkdownInlineAction: Sendable {
    public struct Group: Sendable {
        let additionalActions: [MarkdownInlineAction]
        let badge: String
        let accessibilityLabel: String
        let previousTitle: String
        let nextTitle: String
        let openTitle: String
        let position: @Sendable (_ page: Int, _ count: Int) -> String

        public init(additionalActions: [MarkdownInlineAction], badge: String, accessibilityLabel: String, previousTitle: String,
                    nextTitle: String, openTitle: String, position: @escaping @Sendable (_ page: Int, _ count: Int) -> String) {
            self.additionalActions = additionalActions
            self.badge = badge
            self.accessibilityLabel = accessibilityLabel
            self.previousTitle = previousTitle
            self.nextTitle = nextTitle
            self.openTitle = openTitle
            self.position = position
        }
    }

    /// What the inline button shows. Summaries and closures are read when they are used, so they do not rebuild the button.
    struct Appearance: Equatable {
        let title: String
        let systemImage: String
        let badge: String?
        let accessibilityLabel: String
        let canOpen: Bool
        let hasSummary: Bool
    }

    let title: String
    let systemImage: String
    let summary: String
    let summaryActionTitle: String
    let open: (@MainActor () -> Void)?
    let group: Group?

    public init(title: String, systemImage: String, summary: String, summaryActionTitle: String,
                open: (@MainActor () -> Void)?, group: Group? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.summary = summary
        self.summaryActionTitle = summaryActionTitle
        self.open = open
        self.group = group
    }

    /// Only actions with a summary get a page, so a group whose sources lack summaries shows no empty pages.
    var summaryPages: [MarkdownInlineAction] {
        ([self] + (group?.additionalActions ?? [])).filter { !$0.summary.isEmpty }
    }

    var appearance: Appearance {
        Appearance(title: title, systemImage: systemImage, badge: group?.badge, accessibilityLabel: group?.accessibilityLabel ?? title,
                   canOpen: open != nil, hasSummary: !summaryPages.isEmpty)
    }
}
