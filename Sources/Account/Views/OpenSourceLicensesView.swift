//
//  OpenSourceLicensesView.swift
//  ArtemisCore
//

import SwiftUI

/// The third-party libraries of the app, each with the name of its license and a link to the license text.
struct OpenSourceLicensesView: View {
    let libraries: [OpenSourceLibrary]

    var body: some View {
        List {
            Section(footer: Text(.aboutLicensesFooter)) {
                ForEach(libraries) { library in
                    Link(destination: library.licenseURL) {
                        LabeledContent(library.name, value: library.license)
                    }
                }
            }
        }
        .navigationTitle(String(localized: .aboutLicenses))
        .navigationBarTitleDisplayMode(.inline)
    }
}
