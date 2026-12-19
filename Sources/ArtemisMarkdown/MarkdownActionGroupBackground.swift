import DesignLibrary
import UIKit

/// Keeps the two capsules inside one TextKit attachment and one button.
final class MarkdownActionGroupBackground: UIView {
    private let titleCapsule = UIView()
    private let badgeCapsule = UIView()
    private let badgeLabel = UILabel()

    var badgeWidth: CGFloat { ceil(badgeLabel.intrinsicContentSize.width) + .m + .s }

    init(badge: String, font: UIFont) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        titleCapsule.backgroundColor = .systemGray5
        badgeCapsule.backgroundColor = .systemGray4
        badgeLabel.text = badge
        badgeLabel.font = font
        badgeLabel.textColor = .label
        badgeLabel.textAlignment = .center
        addSubview(badgeCapsule)
        addSubview(titleCapsule)
        addSubview(badgeLabel)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let trailing: CGRectEdge = effectiveUserInterfaceLayoutDirection == .rightToLeft ? .minXEdge : .maxXEdge
        let (badge, title) = bounds.divided(atDistance: badgeWidth, from: trailing)
        badgeLabel.frame = badge
        badgeCapsule.frame = badge.insetBy(dx: -.s, dy: 0).intersection(bounds)
        titleCapsule.frame = title
        titleCapsule.layer.cornerRadius = title.height / 2
        badgeCapsule.layer.cornerRadius = badge.height / 2
    }
}
