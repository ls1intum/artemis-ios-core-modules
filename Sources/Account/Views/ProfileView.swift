//
//  ProfileView.swift
//  
//
//  Created by Sven Andabaka on 19.05.23.
//

import Common
import DesignLibrary
import PhotosUI
import RswiftResources
import SwiftUI
import SharedModels

struct ProfileView: View {

    @Environment(\.dismiss) var dismiss

    let account: Account

    @State private var viewModel: ProfilePictureViewModel
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var isConfirmingDeletion = false

    init(account: Account) {
        self.account = account
        _viewModel = State(initialValue: ProfilePictureViewModel(account: account))
    }

    var body: some View {
        NavigationView {
            List {
                profilePictureSection
                Section(R.string.localizable.fullNameLabel()) {
                    Text(viewModel.account.name)
                }
                Section(R.string.localizable.loginLabel()) {
                    Text(viewModel.account.login)
                }
                Section(R.string.localizable.emailLabel()) {
                    Text(viewModel.account.email)
                }
                if let visibleRegistrationNumber = account.visibleRegistrationNumber {
                    Section(R.string.localizable.registrationNumberLabel()) {
                        Text(visibleRegistrationNumber)
                    }
                }
                if let createdDate = account.createdDate {
                    Section(R.string.localizable.joinedLabel()) {
                        Text(createdDate.mediumDateShortTime)
                    }
                }
            }
            .navigationTitle(R.string.localizable.accountInformationNavigationTitle())
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) {
                            dismiss()
                        }
                    }
                }
                .onChange(of: selectedPhoto) { _, photo in
                    guard let photo else {
                        return
                    }
                    Task {
                        await upload(photo)
                    }
                }
                .confirmationDialog(R.string.localizable.removeProfilePictureTitle(),
                                    isPresented: $isConfirmingDeletion,
                                    titleVisibility: .visible) {
                    Button(R.string.localizable.removeProfilePicture(), role: .destructive) {
                        Task {
                            await viewModel.deletePicture()
                        }
                    }
                }
                .alert(R.string.localizable.profilePictureFailed(),
                       isPresented: Binding(get: { failureMessage != nil }, set: { _ in viewModel.dismissError() })) {
                    Button(R.string.localizable.close()) {}
                } message: {
                    Text(failureMessage ?? "")
                }
        }
    }

    private var failureMessage: String? {
        guard case let .failed(error) = viewModel.state else {
            return nil
        }
        return error.description
    }

    private var profilePictureSection: some View {
        Section {
            // Next to the picture as long as the buttons fit, below it at the large text sizes.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: .l) {
                    pictureView
                    pictureActions(alignment: .leading)
                }
                VStack(spacing: .m) {
                    pictureView
                    pictureActions(alignment: .center)
                }
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
        } footer: {
            Text(R.string.localizable.profilePictureRequirements())
        }
    }

    private var pictureView: some View {
        picture
            .frame(width: 100, height: 100)
            .clipShape(.rect(cornerRadius: .m))
            .overlay {
                if viewModel.isSaving {
                    ProgressView()
                        .padding(.m)
                        .background(.regularMaterial, in: .rect(cornerRadius: .m))
                }
            }
            .accessibilityHidden(true)
    }

    private func pictureActions(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: .m) {
            PhotosPicker(selection: $selectedPhoto, matching: .images) {
                Label(R.string.localizable.chooseProfilePicture(), systemImage: "photo")
            }
            .disabled(viewModel.isSaving)
            if viewModel.hasPicture {
                Button(R.string.localizable.removeProfilePicture(), systemImage: "trash", role: .destructive) {
                    isConfirmingDeletion = true
                }
                .disabled(viewModel.isSaving)
            }
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
    }

    @ViewBuilder private var picture: some View {
        if let pictureUrl = viewModel.account.imagePath {
            ArtemisAsyncImage(imageURL: pictureUrl) {
                placeholder
            }
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        Image(systemName: "person.crop.square.fill")
            .resizable()
            .scaledToFit()
            .foregroundStyle(.secondary)
    }

    private func upload(_ photo: PhotosPickerItem) async {
        defer {
            // Picking the same photo again must start a new upload.
            selectedPhoto = nil
        }
        guard let data = try? await photo.loadTransferable(type: Data.self) else {
            // The failure is shown to the user by the view model.
            viewModel.failedToLoadImage()
            return
        }
        await viewModel.upload(imageData: data)
    }
}
