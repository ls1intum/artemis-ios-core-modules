import DesignLibrary
import SwiftUI

/// A field for the password with a button that shows and hides it.
struct PasswordField: View {
    @Binding var password: String
    var focusedField: FocusState<LoginView.FocusField?>.Binding

    @State private var isPasswordVisible = false
    @State private var restoresFocus = false

    var body: some View {
        HStack(spacing: .s) {
            field
                .textContentType(.password)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
                .focused(focusedField, equals: .password)
                .submitLabel(.continue)
            Button(
                isPasswordVisible ? .loginHidePassword : .loginShowPassword,
                systemImage: isPasswordVisible ? "eye.slash" : "eye",
                action: toggleVisibility
            )
            .labelStyle(.iconOnly)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
        }
    }

    @ViewBuilder private var field: some View {
        if isPasswordVisible {
            TextField(.loginYourPasswordLabel, text: $password)
                .onAppear(perform: restoreFocus)
        } else {
            SecureField(.loginYourPasswordLabel, text: $password)
                .onAppear(perform: restoreFocus)
        }
    }

    private func toggleVisibility() {
        // The other field replaces the focused one, which would close the keyboard.
        restoresFocus = focusedField.wrappedValue == .password
        isPasswordVisible.toggle()
    }

    private func restoreFocus() {
        guard restoresFocus else {
            return
        }
        restoresFocus = false
        focusedField.wrappedValue = .password
    }
}
