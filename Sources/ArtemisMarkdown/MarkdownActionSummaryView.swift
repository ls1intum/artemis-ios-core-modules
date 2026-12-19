import SwiftUI

struct MarkdownActionSummaryView: View {
    private let actions: [MarkdownInlineAction]
    private let group: MarkdownInlineAction.Group?
    private let resize: (CGFloat) -> Void
    private let open: (@escaping @MainActor () -> Void) -> Void
    @State private var page = 0

    init(action: MarkdownInlineAction, resize: @escaping (CGFloat) -> Void,
         open: @escaping (@escaping @MainActor () -> Void) -> Void) {
        self.actions = [action] + (action.group?.additionalActions ?? [])
        self.group = action.group
        self.resize = resize
        self.open = open
    }

    var body: some View {
        let action = actions[page]
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let group, actions.count > 1 {
                    navigation(group)
                }
                Label(action.title, systemImage: action.systemImage)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                if !action.summary.isEmpty {
                    Text(action.summary).font(.body)
                }
                if let group, let openSource = action.open {
                    Button(group.openTitle) { open(openSource) }
                        .frame(minHeight: 44)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { resize($0) }
        }
        .id(page)
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { drag in
            guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
            move(by: drag.translation.width < 0 ? 1 : -1)
        })
    }

    private func navigation(_ group: MarkdownInlineAction.Group) -> some View {
        HStack {
            Button {
                move(by: -1)
            } label: {
                Label(group.previousTitle, systemImage: "chevron.backward")
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .disabled(page == 0)
            Text("\(page + 1) / \(actions.count)").monospacedDigit()
            Button {
                move(by: 1)
            } label: {
                Label(group.nextTitle, systemImage: "chevron.forward")
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .disabled(page == actions.count - 1)
        }
        .frame(maxWidth: .infinity)
    }

    private func move(by offset: Int) {
        page = min(max(page + offset, 0), actions.count - 1)
    }
}
