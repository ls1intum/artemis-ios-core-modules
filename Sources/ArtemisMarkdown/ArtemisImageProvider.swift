//
//  ArtemisImageProvider.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 25.10.24.
//

import DesignLibrary
@preconcurrency import MarkdownUI
import Kingfisher
import NetworkImage
import SwiftUI

struct ArtemisImageProvider: ImageProvider {
    static let assetProvider = AssetImageProvider(name: {
        $0.host(percentEncoded: false) ?? ""
    }, bundle: .module)

    @ViewBuilder
    func makeImage(url: URL?) -> some View {
        if url?.absoluteString.contains("local://") == true {
            Self.assetProvider.makeImage(url: url)
        } else {
            ImagePreview(url: url)
        }
    }
}

private struct ImagePreview: View {
    @Namespace private var namespace
    @Environment(\.imagePreviewsEnabled) private var enabled
    @Environment(\.imagePreviewShareControl) private var shareControl
    let url: URL?
    private let id = UUID()

    nonisolated init(url: URL?) {
        self.url = url
    }

    @State private var showPreview = false
    @State private var image: UIImage?

    var body: some View {
        ArtemisAsyncImage(imageURL: url, onSuccess: { result in
            image = result.image
        }) {
        }
        .scaledToFit()
        .frame(maxWidth: .infinity, maxHeight: 400, alignment: .leading)
        .matchedTransitionSource(id: id, in: namespace)
        .modifier(ConditionalTapModifier(enabled: enabled) {
            showPreview = true
        })
        .navigationDestination(isPresented: $showPreview) {
            GeometryReader { [image, shareControl, url] proxy in
                if let image {
                    ZoomableImagePreview(image: image)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                if let shareControl {
                                    shareControl(image, url)
                                } else {
                                    ShareLink(item: Image(uiImage: image),
                                              preview: SharePreview(String(localized: .markdownSharedImage), image: Image(uiImage: image)))
                                }
                            }
                        }
                } else {
                    ArtemisAsyncImage(imageURL: url) {}
                        .scaledToFit()
                }
            }
            .ignoresSafeArea()
            .navigationTransition(.zoom(sourceID: id, in: namespace))
        }
    }

    // Only add the gesture if needed, otherwise this may override other tap gestures
    private struct ConditionalTapModifier: ViewModifier {
        let enabled: Bool
        let action: () -> Void

        func body(content: Content) -> some View {
            if enabled {
                content
                    .onTapGesture(perform: action)
            } else {
                content
            }
        }
    }
}

private enum ImagePreviewEnvironmentKey: EnvironmentKey {
    static let defaultValue = false
}

private enum ImagePreviewShareControlEnvironmentKey: EnvironmentKey {
    static let defaultValue: (@MainActor @Sendable (UIImage, URL?) -> AnyView)? = nil
}

public extension EnvironmentValues {
    /// The control that shares the image of a preview, in place of the default one, which shares it at once. It gets the
    /// image and the URL it was loaded from. An app sets it to ask the user first, for example because the image comes
    /// from a private conversation.
    var imagePreviewShareControl: (@MainActor @Sendable (UIImage, URL?) -> AnyView)? {
        get {
            self[ImagePreviewShareControlEnvironmentKey.self]
        }
        set {
            self[ImagePreviewShareControlEnvironmentKey.self] = newValue
        }
    }

    var imagePreviewsEnabled: Bool {
        get {
            self[ImagePreviewEnvironmentKey.self]
        }
        set {
            self[ImagePreviewEnvironmentKey.self] = newValue
        }
    }
}

struct ArtemisInlineImageProvider: InlineImageProvider {
    static let assetProvider = AssetInlineImageProvider(name: {
        $0.host(percentEncoded: false) ?? ""
    }, bundle: .module)

    func image(with url: URL, label: String) async throws -> Image {
        if url.absoluteString.contains("local://") {
            return try await Self.assetProvider.image(with: url, label: label)
        } else {
            // Load image manually here so that we can scale it down to a max width
            let image = try await DefaultNetworkImageLoader.shared.image(from: url)
            let desiredWidth = Double(min(image.width, 220))
            let actualWidth = Double(image.width)
            let scale = actualWidth / desiredWidth
            return Image(image, scale: scale, label: Text(label))
        }
    }
}
