//
//  AboutView.swift
//  ArtemisCore
//

import Common
import RswiftResources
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
                    LabeledContent(R.string.localizable.aboutVersion(), value: version)
                        .textSelection(.enabled)
                }
                Link(destination: information.bugReportURL) {
                    Label(R.string.localizable.aboutReportBug(), systemImage: "ladybug")
                }
            }
            Section {
                NavigationLink {
                    OpenSourceLicensesView(libraries: information.libraries)
                } label: {
                    Label(R.string.localizable.aboutLicenses(), systemImage: "doc.text")
                }
            }
        }
        .navigationTitle(R.string.localizable.aboutNavigationTitle())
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
            Section(R.string.localizable.aboutLegalHeader()) {
                if let privacyURL = details.privacyURL {
                    Link(destination: privacyURL) {
                        Label(R.string.localizable.aboutPrivacyPolicy(), systemImage: "hand.raised")
                    }
                }
                if let imprintURL = details.imprintURL {
                    Link(destination: imprintURL) {
                        Label(R.string.localizable.aboutImprint(), systemImage: "building.columns")
                    }
                }
            }
        }
    }
}
