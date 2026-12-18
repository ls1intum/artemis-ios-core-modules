import Common
import SharedModels
import SharedServices
import XCTest
@testable import Account

/// The account menu shows the signed-in user. It must not stay empty when the app has not stored the account yet.
@MainActor
final class AccountNavigationBarMenuViewModelTests: XCTestCase {
    private final class ServiceFake: AccountService, @unchecked Sendable {
        // The fake is only used from the main actor in these tests.
        var requests = 0
        var result: DataState<Account> = .done(response: .mock)

        func getAccount() async -> DataState<Account> {
            requests += 1
            return result
        }

        func updateLLMSelection(_ selection: AiSelectionDecision) async -> NetworkResponse {
            .success
        }
    }

    func testStoredAccountIsShownWithoutARequest() {
        let service = ServiceFake()

        let viewModel = AccountNavigationBarMenuViewModel(accountService: service, cachedAccount: { .mock })

        XCTAssertEqual(viewModel.account.value?.login, Account.mock.login)
        XCTAssertNil(viewModel.loadTask)
        XCTAssertEqual(service.requests, 0)
    }

    func testAccountIsLoadedWhenTheAppHasNoneStored() async {
        let service = ServiceFake()

        let viewModel = AccountNavigationBarMenuViewModel(accountService: service, cachedAccount: { nil })
        await viewModel.loadTask?.value

        XCTAssertEqual(viewModel.account.value?.login, Account.mock.login)
        XCTAssertEqual(service.requests, 1)
    }

    func testFailedLoadShowsTheErrorAndRetryLoadsAgain() async {
        let service = ServiceFake()
        service.result = .failure(error: UserFacingError(title: "offline"))
        let viewModel = AccountNavigationBarMenuViewModel(accountService: service, cachedAccount: { nil })
        await viewModel.loadTask?.value
        guard case .failure = viewModel.account else {
            return XCTFail("Expected the failed load to be shown")
        }

        service.result = .done(response: .mock)
        viewModel.getAccount()
        await viewModel.loadTask?.value

        XCTAssertEqual(viewModel.account.value?.login, Account.mock.login)
        XCTAssertEqual(service.requests, 2)
    }

    func testRetryWhileLoadingDoesNotStartASecondRequest() async {
        let service = ServiceFake()
        let viewModel = AccountNavigationBarMenuViewModel(accountService: service, cachedAccount: { nil })

        viewModel.getAccount()
        await viewModel.loadTask?.value

        XCTAssertEqual(service.requests, 1)
    }

    func testMenuLoadsTheAccountWhenTheStoredOneIsGone() {
        var stored: Account? = .mock
        let viewModel = AccountNavigationBarMenuViewModel(accountService: ServiceFake(), cachedAccount: { stored })
        XCTAssertEqual(viewModel.account.value?.login, Account.mock.login)

        stored = nil
        viewModel.getAccount()

        XCTAssertNil(viewModel.account.value, "Without a stored account the menu loads it again")
    }
}
