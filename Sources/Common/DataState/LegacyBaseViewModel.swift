import Foundation
import SwiftUI

/// The former `BaseViewModel` that is based on `ObservableObject`.
///
/// It only exists so that view models can move to the `@Observable` `BaseViewModel` one at a time.
/// Do not use it in new code. It is removed once no view model inherits from it.
@MainActor
open class LegacyBaseViewModel: ObservableObject {

    @Published public private(set) var error: UserFacingError? {
        didSet {
            showError = error != nil
        }
    }
    @Published public var showError = false

    @Published public var isLoading = false

    public init() { }

    public func presentError(userFacingError: UserFacingError) {
        error = userFacingError
    }
}
