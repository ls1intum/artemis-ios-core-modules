import DesignLibrary
import SwiftUI

/// The symbol of a conversation in place of a profile picture.
struct ConversationSymbolView: View {
    let systemImage: String
    let size: CGFloat

    var body: some View {
        Image(systemName: systemImage)
            .resizable()
            .scaledToFit()
            .foregroundStyle(.white)
            .padding(0.25 * size)
            .frame(width: size, height: size)
            .background(Color.Artemis.primaryButtonColor)
    }
}
