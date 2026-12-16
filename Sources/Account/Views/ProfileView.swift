//
//  ProfileView.swift
//  
//
//  Created by Sven Andabaka on 19.05.23.
//

import Common
import DesignLibrary
import PhotosUI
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
                Section(String(localized: .fullNameLabel)) {
                    Text(viewModel.account.name)
                }
                Section(String(localized: .loginLabel)) {
                    Text(viewModel.account.login)
                }
                Section(String(localized: .emailLabel)) {
                    Text(viewModel.account.email)
                }
                if let visibleRegistrationNumber = account.visibleRegistrationNumber {
                    Section(String(localized: .registrationNumberLabel)) {
                        Text(visibleRegistrationNumber)
                    }
                }
                if let createdDate = account.createdDate {
                    Section(String(localized: .joinedLabel)) {
                        Text(createdDate.mediumDateShortTime)
                    }
                }
            }
            .navigationTitle(String(localized: .accountInformationNavigationTitle))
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
                .confirmationDialog(String(localized: .removeProfilePictureTitle),
                                    isPresented: $isConfirmingDeletion,
                                    titleVisibility: .visible) {
                    Button(String(localized: .removeProfilePicture), role: .destructive) {
                        Task {
                            await viewModel.deletePicture()
                        }
                    }
                }
                .alert(String(localized: .profilePictureFailed),
                       isPresented: Binding(get: { failureMessage != nil }, set: { _ in viewModel.dismissError() })) {
                    Button(String(localized: .close)) {}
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
            Text(.profilePictureRequirements)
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
                Label(String(localized: .chooseProfilePicture), systemImage: "photo")
            }
            .disabled(viewModel.isSaving)
            if viewModel.hasPicture {
                Button(String(localized: .removeProfilePicture), systemImage: "trash", role: .destructive) {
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
