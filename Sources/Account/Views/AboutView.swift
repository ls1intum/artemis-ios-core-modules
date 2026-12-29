//
//  AboutView.swift
//  ArtemisCore
//

import Common
import SwiftUI
import UserStore

/// The legal documents of the server, the version of the app, where to report a bug and the licenses of the libraries.
public struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    private let information: AboutInformation?
    private let details: AboutDetails

    init(information: AboutInformation) {
        self.information = information
        details = AboutDetails(serverURL: UserSessionFactory.shared.institution?.baseURL, bundleInfo: Bundle.main.infoDictionary ?? [:])
    }

    /// Before the login, only the server that the user selected and the version of the app are known.
    public init(serverURL: URL?) {
        information = nil
        details = AboutDetails(serverURL: serverURL, bundleInfo: Bundle.main.infoDictionary ?? [:])
    }

    public var body: some View {
        List {
            legalSection
            Section {
                if let version = details.version {
                    LabeledContent(.aboutVersion, value: version)
                        .textSelection(.enabled)
                }
                if let information {
                    Link(destination: information.bugReportURL) {
                        Label(.aboutReportBug, systemImage: "ladybug")
                    }
                }
            }
            if let information {
                Section {
                    NavigationLink {
                        OpenSourceLicensesView(libraries: information.libraries)
                    } label: {
                        Label(.aboutLicenses, systemImage: "doc.text")
                    }
                }
            }
        }
        .navigationTitle(.aboutNavigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .close) {
                    dismiss()
                }
            }
        }
    }

    @ViewBuilder private var legalSection: some View {
        if details.privacyURL != nil || details.imprintURL != nil {
            Section(.aboutLegalHeader) {
                if let privacyURL = details.privacyURL {
                    Link(destination: privacyURL) {
                        Label(.aboutPrivacyPolicy, systemImage: "hand.raised")
                    }
                }
                if let imprintURL = details.imprintURL {
                    Link(destination: imprintURL) {
                        Label(.aboutImprint, systemImage: "building.columns")
                    }
                }
            }
        }
    }
}
