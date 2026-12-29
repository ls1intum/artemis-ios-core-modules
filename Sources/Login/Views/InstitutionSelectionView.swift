//
//  File.swift
//
//
//  Created by Sven Andabaka on 01.03.23.
//

import Common
import DesignLibrary
import ProfileInfo
import SwiftUI
import UserStore

public struct InstitutionSelectionView: View {
    @Binding var institution: InstitutionIdentifier
    @State private var viewModel = InstitutionSelectionViewModel()

    var handleProfileInfoCompletion: @MainActor (ProfileInfo?) -> Void

    public init(
        institution: Binding<InstitutionIdentifier>,
        handleProfileInfoCompletion: @escaping @MainActor (ProfileInfo?) -> Void
    ) {
        self._institution = institution
        self.handleProfileInfoCompletion = handleProfileInfoCompletion
    }

    public var body: some View {
        ScrollViewReader { scrollView in
            institutions(scrollView: scrollView)
        }
        .disabled(viewModel.isSelecting)
        .alert(.accountSelectArtemisInstanceError, isPresented: $viewModel.showError, actions: { })
        .onDisappear(perform: viewModel.cancel)
    }

    private func institutions(scrollView: ScrollViewProxy) -> some View {
        List(InstitutionIdentifier.allCases) { institutionIdentifier in
            Group {
                if case .custom = institutionIdentifier {
                    CustomInstanceCell(
                        viewModel: viewModel,
                        currentInstitution: $institution,
                        institution: institutionIdentifier,
                        handleProfileInfoCompletion: handleProfileInfoCompletion)
                    // The list only keeps the focused text field above the keyboard, not the button below it.
                    .task {
                        for await _ in NotificationCenter.default.notifications(named: UIResponder.keyboardDidShowNotification) {
                            withAnimation {
                                scrollView.scrollTo(institutionIdentifier.id, anchor: .bottom)
                            }
                        }
                    }
                } else {
                    InstanceCell(
                        viewModel: viewModel,
                        currentInstitution: $institution,
                        institution: institutionIdentifier,
                        handleProfileInfoCompletion: handleProfileInfoCompletion)
                }
            }
            .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
    }
}

private struct CustomInstanceCell: View {
    @Environment(\.dismiss) var dismiss

    let viewModel: InstitutionSelectionViewModel
    @Binding var currentInstitution: InstitutionIdentifier

    @State private var customUrl = ""

    var institution: InstitutionIdentifier
    var handleProfileInfoCompletion: @MainActor (ProfileInfo?) -> Void

    /// The entry in the list has no address, unlike the server that the user entered.
    private var isSelected: Bool {
        if case .custom = currentInstitution { true } else { false }
    }

    var body: some View {
        VStack {
            HStack {
                InstitutionLogo(institution: institution)
                    .frame(width: .mediumImage)
                Text(institution.name)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .frame(width: .smallImage)
                        .foregroundColor(Color.Artemis.artemisBlue)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(institution.name)
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            TextField(.accountSelectArtemisInstanceCustomInstance, text: $customUrl)
                .textFieldStyle(ArtemisTextField())
                .keyboardType(.URL)
                .background(Color.gray.opacity(0.2))
            Button(.select, action: select)
                .buttonStyle(ArtemisButton())
                .loadingIndicator(isLoading: .constant(viewModel.isSelecting(institution)))
        }
        .frame(maxWidth: .infinity)
        .padding(.l)
        .cardModifier()
        .onAppear {
            if case .custom(let url) = currentInstitution {
                customUrl = url?.absoluteString ?? ""
            }
        }
    }

    @MainActor
    func select() {
        guard let url = CustomInstanceURL.normalized(customUrl) else {
            viewModel.showError = true
            return
        }
        Task {
            if let profileInfo = await viewModel.select(.custom(url)) {
                handleProfileInfoCompletion(profileInfo)
                dismiss()
            }
        }
    }
}

private struct InstanceCell: View {
    @Environment(\.dismiss) var dismiss

    let viewModel: InstitutionSelectionViewModel
    @Binding var currentInstitution: InstitutionIdentifier

    var institution: InstitutionIdentifier
    var handleProfileInfoCompletion: @MainActor (ProfileInfo?) -> Void

    var body: some View {
        Button(action: select) {
            HStack {
                InstitutionLogo(institution: institution)
                    .frame(width: .mediumImage)
                    .accessibilityHidden(true)
                Text(institution.name)
                Spacer()
                if currentInstitution == institution {
                    Image(systemName: "checkmark.circle.fill")
                        .frame(width: .smallImage)
                        .foregroundColor(Color.Artemis.artemisBlue)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.l)
            .cardModifier()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(currentInstitution == institution ? .isSelected : [])
        .loadingIndicator(isLoading: .constant(viewModel.isSelecting(institution)))
    }

    @MainActor
    func select() {
        Task {
            if let profileInfo = await viewModel.select(institution) {
                handleProfileInfoCompletion(profileInfo)
                dismiss()
            }
        }
    }
}

/// Shows the logo of Artemis until the logo of the university is loaded, as its server can answer late or never.
struct InstitutionLogo: View {
    var institution: InstitutionIdentifier

    var body: some View {
        AsyncImage(url: institution.logo) { phase in
            (phase.image ?? Image("Artemis-Logo", bundle: .module))
                .resizable()
                .scaledToFit()
        }
    }
}

// MARK: - InstitutionIdentifier+Logo

extension InstitutionIdentifier {
    var logo: URL? {
        baseURL.flatMap { URL(string: "public/images/logo.png", relativeTo: $0) }
    }
}
