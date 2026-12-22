import DesignLibrary
import SwiftUI

struct MarkdownActionSummaryView: View {
    private let pages: [MarkdownInlineAction]
    private let group: MarkdownInlineAction.Group?
    private let resize: (CGFloat) -> Void
    private let open: (@escaping @MainActor () -> Void) -> Void
    @State private var page = 0
    @State private var navigationHeight: CGFloat = 0
    @State private var contentHeight: CGFloat = 0

    init(action: MarkdownInlineAction, resize: @escaping (CGFloat) -> Void,
         open: @escaping (@escaping @MainActor () -> Void) -> Void) {
        self.pages = action.summaryPages
        self.group = action.group
        self.resize = resize
        self.open = open
    }

    var body: some View {
        let action = pages[page]
        VStack(alignment: .leading, spacing: 0) {
            // Outside the scroll view, so the controls stay visible and keep VoiceOver focus while paging.
            if let group, pages.count > 1 {
                navigation(group)
                    .padding([.horizontal, .top])
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { navigationHeight = $0 }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: .m) {
                    Label(action.title, systemImage: action.systemImage)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text(action.summary).font(.body)
                    if let group, let openSource = action.open {
                        Button(group.openTitle) { open(openSource) }
                            .frame(minHeight: .buttonMinSize)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .id(page)
        }
        .onChange(of: navigationHeight + contentHeight) { _, height in resize(height) }
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { drag in
            guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
            move(by: drag.translation.width < 0 ? 1 : -1)
        }, including: pages.count > 1 ? .all : .subviews)
    }

    private func navigation(_ group: MarkdownInlineAction.Group) -> some View {
        HStack {
            Button {
                move(by: -1)
            } label: {
                Label(group.previousTitle, systemImage: "chevron.backward")
                    .labelStyle(.iconOnly)
                    .frame(minWidth: .buttonMinSize, minHeight: .buttonMinSize)
                    .contentShape(Rectangle())
            }
            .disabled(page == 0)
            Text(group.position(page + 1, pages.count)).monospacedDigit()
            Button {
                move(by: 1)
            } label: {
                Label(group.nextTitle, systemImage: "chevron.forward")
                    .labelStyle(.iconOnly)
                    .frame(minWidth: .buttonMinSize, minHeight: .buttonMinSize)
                    .contentShape(Rectangle())
            }
            .disabled(page == pages.count - 1)
        }
        .frame(maxWidth: .infinity)
    }

    private func move(by offset: Int) {
        page = min(max(page + offset, 0), pages.count - 1)
    }
}
