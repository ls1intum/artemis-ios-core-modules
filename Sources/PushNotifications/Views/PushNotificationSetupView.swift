//
//  PushNotificationSetupView.swift
//  
//
//  Created by Sven Andabaka on 11.03.23.
//

import SwiftUI
import DesignLibrary

public struct PushNotificationSetupView: View {

    @State private var viewModel = PushNotificationSetupViewModel()

    @Environment(\.dismiss) var dismiss

    private let shouldCloseOnSkip: Bool

    public init(shouldCloseOnSkip: Bool = false) {
        self.shouldCloseOnSkip = shouldCloseOnSkip
    }

    public var body: some View {
        VStack(spacing: .l) {
            Image("notifications", bundle: .module)
                .resizable()
                .scaledToFit()
                .containerRelativeFrame(.horizontal) { width, _ in
                    width * 0.8
                }
            Text(.pushNotificationSettingsReceiveLabel)
                .bold()
            VStack(spacing: .m) {
                Text(.pushNotificationSettingsReceiveInformation)
                Text(.pushNotificationSettingsCourseHint)
            }
                .font(.caption)
                .padding(.l)
            Button(.register) {
                viewModel.isLoading = true
                Task {
                    await viewModel.register()
                }
            }
                .buttonStyle(ArtemisButton())
            Button(.skip) {
                viewModel.skip()
                if shouldCloseOnSkip {
                    dismiss()
                }
            }
                .buttonStyle(ArtemisButton(priority: .secondary))
        }
            .loadingIndicator(isLoading: $viewModel.isLoading)
            .alert(isPresented: isErrorPresented, error: viewModel.error, actions: {})
            .padding(.l)
    }

    private var isErrorPresented: Binding<Bool> {
        Binding {
            viewModel.showError
        } set: { isPresented in
            if !isPresented {
                viewModel.dismissError()
            }
        }
    }
}
