import DesignLibrary
import UIKit

/// Marks the count at the trailing end of the button's own tinted capsule, so a group looks like a single citation.
final class MarkdownActionGroupBackground: UIView {
    let badgeSegment = UIView()
    private let badgeLabel = UILabel()

    var badgeWidth: CGFloat { ceil(badgeLabel.intrinsicContentSize.width) + .m + .s }

    init(badge: String, font: UIFont) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        clipsToBounds = true
        accessibilityElementsHidden = true
        badgeLabel.text = badge
        badgeLabel.font = font
        badgeLabel.textAlignment = .center
        addSubview(badgeSegment)
        addSubview(badgeLabel)
        tintColorDidChange()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        // Layered on the tinted fill, the same tint gives a stronger shade of the title's color in light and dark mode.
        badgeSegment.backgroundColor = tintColor.withAlphaComponent(0.15)
        badgeLabel.textColor = tintColor
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let isRightToLeft = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let (badge, _) = bounds.divided(atDistance: min(badgeWidth, bounds.width), from: isRightToLeft ? .minXEdge : .maxXEdge)
        badgeLabel.frame = badge
        badgeSegment.frame = badge
        // Clipping to the capsule rounds only the outer end. The edge toward the title stays straight.
        layer.cornerRadius = bounds.height / 2
    }
}
