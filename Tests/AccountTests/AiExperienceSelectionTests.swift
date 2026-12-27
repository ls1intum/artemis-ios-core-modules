import SharedModels
import XCTest
@testable import Account

/// VoiceOver reads only the chosen option as selected.
@MainActor
final class AiExperienceSelectionTests: XCTestCase {
    private let options: [AiSelectionDecision] = [.cloudAI, .localAI, .noAI]

    func testOnlyTheChosenOptionIsSelected() {
        let model = AiExperienceSettingsViewModel()
        for option in options {
            model.selection = option

            XCTAssertEqual(options.filter(model.isSelected), [option])
        }
    }

    func testNoOptionIsSelectedBeforeTheFirstChoice() {
        let model = AiExperienceSettingsViewModel()
        model.selection = nil

        XCTAssertEqual(options.filter(model.isSelected), [])
    }
}
