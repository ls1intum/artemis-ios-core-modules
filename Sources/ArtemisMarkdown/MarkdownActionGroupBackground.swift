import DesignLibrary
import UIKit

/// Keeps the two capsules inside one TextKit attachment and one button.
final class MarkdownActionGroupBackground: UIView {
    let titleCapsule = UIView()
    let badgeCapsule = UIView()
    private let badgeLabel = UILabel()

    var badgeWidth: CGFloat { ceil(badgeLabel.intrinsicContentSize.width) + .m + .s }

    init(badge: String, font: UIFont) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        // The gray scale runs the other way in dark mode, so the count capsule stays the darker one in both.
        titleCapsule.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? .systemGray4 : .systemGray5 }
        badgeCapsule.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? .systemGray5 : .systemGray4 }
        badgeLabel.text = badge
        badgeLabel.font = font
        badgeLabel.textColor = .label
        badgeLabel.textAlignment = .center
        addSubview(badgeCapsule)
        addSubview(titleCapsule)
        addSubview(badgeLabel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let trailing: CGRectEdge = effectiveUserInterfaceLayoutDirection == .rightToLeft ? .minXEdge : .maxXEdge
        let (badge, title) = bounds.divided(atDistance: min(badgeWidth, bounds.width), from: trailing)
        badgeLabel.frame = badge
        // The count capsule spans the whole bubble, so the title's round end lies on it without a seam.
        badgeCapsule.frame = bounds
        titleCapsule.frame = title
        titleCapsule.layer.cornerRadius = title.height / 2
        badgeCapsule.layer.cornerRadius = bounds.height / 2
    }
}
