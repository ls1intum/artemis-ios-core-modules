//
//  ArtemisAsyncImage.swift
//  
//
//  Created by Sven Andabaka on 05.05.23.
//

import Common
import SwiftUI
import Kingfisher
import UserStore

public struct ArtemisAsyncImage<Content: View>: View {

    private let imageURL: URL?
    private let errorPlaceholder: () -> Content
    private let onFailure: ((KingfisherError) -> Void)?
    private let onProgress: ((Int64, Int64) -> Void)?
    private let onSuccess: ((RetrieveImageResult) -> Void)?

    @State private var imageLoadingError = false

    public init(imageURL: URL?,
                onFailure: ((KingfisherError) -> Void)? = nil,
                onProgress: ((Int64, Int64) -> Void)? = nil,
                onSuccess: ((RetrieveImageResult) -> Void)? = nil,
                @ViewBuilder errorPlaceholder: @escaping () -> Content) {
        self.imageURL = imageURL
        self.errorPlaceholder = errorPlaceholder
        self.onFailure = onFailure
        self.onSuccess = onSuccess
        self.onProgress = onProgress
    }

    public var body: some View {
        if imageLoadingError {
            errorPlaceholder()
        } else {
            // Read once on the main actor, so both hooks use the same immutable server URL.
            let serverURL = UserSessionFactory.shared.institution?.baseURL
            KFImage.url(imageURL)
                .requestModifier(ImageRequestCookieScope.requestModifier(serverURL: serverURL))
                .redirectHandler(ImageRequestCookieScope.redirectHandler(serverURL: serverURL))
                .placeholder {
                    ProgressView()
                        .frame(width: 200, height: 200)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16)
                                .stroke(.gray)
                        )
                }
                .onFailure { error in
                    imageLoadingError = true
                    onFailure?(error)
                }
                .onSuccess { retrieveImageResult in
                    imageLoadingError = false
                    onSuccess?(retrieveImageResult)
                }
                .onProgress { receivedSize, totalSize in
                    onProgress?(receivedSize, totalSize)
                }
                .resizable()
        }
    }
}
