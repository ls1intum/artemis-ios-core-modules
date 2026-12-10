//
//  BaseViewModel.swift
//
//
//  Created by Sven Andabaka on 12.04.23.
//

import Foundation
import Observation

/// Base class of view models that present an error and a loading state.
///
/// Subclasses are `@Observable` as well. Views hold them with `@State` and bind with `@Bindable`.
@MainActor
@Observable
open class BaseViewModel {

    public private(set) var error: UserFacingError? {
        didSet {
            showError = error != nil
        }
    }
    public var showError = false

    public var isLoading = false

    public init() { }

    public func presentError(userFacingError: UserFacingError) {
        error = userFacingError
    }
}
