//
//  InstitutionSelectionViewModel.swift
//  ArtemisCore
//

import Common
import Foundation
import Observation
import ProfileInfo
import UserStore

/// Switches the university. The request that checks a university goes to the one stored in the user session, so the new
/// one is stored first and the previous one comes back if the check fails or is cancelled.
@Observable
@MainActor
final class InstitutionSelectionViewModel {
    private struct Attempt {
        let id = UUID()
        let institution: InstitutionIdentifier
        let previous: InstitutionIdentifier?
    }

    var showError = false

    var isSelecting: Bool {
        attempt != nil
    }

    private var attempt: Attempt?

    private let loadProfileInfo: () async -> DataState<ProfileInfo>

    init(loadProfileInfo: @escaping () async -> DataState<ProfileInfo> = { await ProfileInfoServiceFactory.shared.getProfileInfo() }) {
        self.loadProfileInfo = loadProfileInfo
    }

    func isSelecting(_ institution: InstitutionIdentifier) -> Bool {
        switch (attempt?.institution, institution) {
        case (.custom, .custom):
            true
        case (let selected, _):
            selected == institution
        }
    }

    /// Returns the profile of the university once it is selected, or `nil` if it is not. One selection runs at a time.
    func select(_ institution: InstitutionIdentifier) async -> ProfileInfo? {
        guard attempt == nil else {
            return nil
        }
        let session = UserSessionFactory.shared
        let current = Attempt(institution: institution, previous: session.institution)
        attempt = current
        session.saveInstitution(identifier: institution)

        let result = await loadProfileInfo()

        guard attempt?.id == current.id else {
            return nil
        }
        guard case .done(let profileInfo) = result else {
            cancel()
            showError = true
            return nil
        }
        attempt = nil
        return profileInfo
    }

    /// Ends a running selection. Its answer is ignored, and the previous university is selected again, unless the user
    /// session has moved on.
    func cancel() {
        guard let attempt else {
            return
        }
        self.attempt = nil
        let session = UserSessionFactory.shared
        if session.institution == attempt.institution, !session.isLoggedIn {
            session.saveInstitution(identifier: attempt.previous)
        }
    }
}
