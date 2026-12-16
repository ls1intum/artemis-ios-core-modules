//
//  AboutView.swift
//  ArtemisCore
//

import Common
import SwiftUI
import UserStore

/// The legal documents of the server, the version of the app, where to report a bug and the licenses of the libraries.
struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    let information: AboutInformation
    let details = AboutDetails(serverURL: UserSessionFactory.shared.institution?.baseURL, bundleInfo: Bundle.main.infoDictionary ?? [:])

    var body: some View {
        List {
            legalSection
            Section {
                if let version = details.version {
                    LabeledContent(.aboutVersion, value: version)
                        .textSelection(.enabled)
                }
                Link(destination: information.bugReportURL) {
                    Label(.aboutReportBug, systemImage: "ladybug")
                }
            }
            Section {
                NavigationLink {
                    OpenSourceLicensesView(libraries: information.libraries)
                } label: {
                    Label(.aboutLicenses, systemImage: "doc.text")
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
