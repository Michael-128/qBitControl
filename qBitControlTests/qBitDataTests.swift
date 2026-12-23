import XCTest
@testable import qBitManager

final class qBitDataTests: XCTestCase {
    
    private class MockDelayClient: MockTorrentClient {
        var fetchCount = 0
        var delayNanoseconds: UInt64 = 50_000_000 // 50 milliseconds
        var shouldThrow = false
        
        override func getMainData(rid: Int = 0) async throws -> MainData {
            fetchCount += 1
            try await Task.sleep(nanoseconds: delayNanoseconds)
            if shouldThrow {
                throw NetworkError.timeout
            }
            return MainData(
                rid: rid,
                full_update: true,
                server_state: nil,
                torrents: nil,
                torrents_removed: nil,
                categories: nil,
                categories_removed: nil,
                tags: nil,
                tags_removed: nil
            )
        }
    }
    
    @MainActor
    override func setUp() {
        super.setUp()
        qBitData.shared.resetConnectionState()
        qBitData.shared.rid = 0
        qBitData.shared.stopPolling()
        ServersHelper.shared.client = nil
        ServersHelper.shared.isLoggedIn = false
        ServersHelper.shared.refreshClientCallCount = 0
    }
    
    @MainActor
    override func tearDown() {
        ServersHelper.shared.client = nil
        ServersHelper.shared.isLoggedIn = false
        super.tearDown()
    }
    
    @MainActor
    func test_initialState_isConnected() {
        XCTAssertEqual(qBitData.shared.connectionStatus, .connected)
    }
    
    @MainActor
    func test_getMainData_whenNotLoggedIn_doesNotFetchAndStaysConnected() async {
        let mockClient = MockDelayClient()
        ServersHelper.shared.client = mockClient
        ServersHelper.shared.isLoggedIn = false
        
        await qBitData.shared.getMainData()
        
        XCTAssertEqual(mockClient.fetchCount, 0)
        XCTAssertEqual(qBitData.shared.connectionStatus, .connected)
    }
    
    @MainActor
    func test_getMainData_onSuccess_setsStatusToConnected() async {
        let mockClient = MockDelayClient()
        ServersHelper.shared.client = mockClient
        ServersHelper.shared.isLoggedIn = true
        qBitData.shared.connectionStatus = .offline
        
        await qBitData.shared.getMainData()
        
        XCTAssertEqual(mockClient.fetchCount, 1)
        XCTAssertEqual(qBitData.shared.connectionStatus, .connected)
    }
    
    @MainActor
    func test_getMainData_onSingleAndSecondFailure_staysConnectedAndPreservesRid() async {
        let mockClient = MockDelayClient()
        mockClient.shouldThrow = true
        ServersHelper.shared.client = mockClient
        ServersHelper.shared.isLoggedIn = true
        qBitData.shared.rid = 42

        await qBitData.shared.getMainData()
        XCTAssertEqual(qBitData.shared.consecutiveFailures, 1)
        XCTAssertEqual(qBitData.shared.connectionStatus, .connected)
        XCTAssertEqual(qBitData.shared.rid, 42)

        await qBitData.shared.getMainData()
        XCTAssertEqual(qBitData.shared.consecutiveFailures, 2)
        XCTAssertEqual(qBitData.shared.connectionStatus, .connected)
        XCTAssertEqual(qBitData.shared.rid, 42)
    }

    @MainActor
    func test_getMainData_onThirdConsecutiveFailure_setsStatusToOfflineAndResetsRid() async {
        let mockClient = MockDelayClient()
        mockClient.shouldThrow = true
        ServersHelper.shared.client = mockClient
        ServersHelper.shared.isLoggedIn = true
        qBitData.shared.rid = 42

        for _ in 0..<qBitData.offlineFailureThreshold {
            await qBitData.shared.getMainData()
        }

        XCTAssertEqual(mockClient.fetchCount, qBitData.offlineFailureThreshold)
        XCTAssertEqual(qBitData.shared.connectionStatus, .offline)
        XCTAssertEqual(qBitData.shared.rid, 0)
    }

    @MainActor
    func test_getMainData_successAfterFailures_resetsConsecutiveFailureCount() async {
        let mockClient = MockDelayClient()
        mockClient.shouldThrow = true
        ServersHelper.shared.client = mockClient
        ServersHelper.shared.isLoggedIn = true

        await qBitData.shared.getMainData()
        await qBitData.shared.getMainData()
        XCTAssertEqual(qBitData.shared.consecutiveFailures, 2)
        XCTAssertEqual(qBitData.shared.connectionStatus, .connected)

        mockClient.shouldThrow = false
        await qBitData.shared.getMainData()
        XCTAssertEqual(qBitData.shared.consecutiveFailures, 0)
        XCTAssertEqual(qBitData.shared.connectionStatus, .connected)

        mockClient.shouldThrow = true
        await qBitData.shared.getMainData()
        XCTAssertEqual(qBitData.shared.consecutiveFailures, 1)
        XCTAssertEqual(qBitData.shared.connectionStatus, .connected)
    }

    private class MockCancelledClient: MockTorrentClient {
        var errorToThrow: Error = CancellationError()

        override func getMainData(rid: Int = 0) async throws -> MainData {
            throw errorToThrow
        }
    }

    @MainActor
    func test_getMainData_onCancellation_doesNotCountAsFailureOrGoOffline() async {
        let mockClient = MockCancelledClient()
        ServersHelper.shared.client = mockClient
        ServersHelper.shared.isLoggedIn = true
        qBitData.shared.rid = 77

        await qBitData.shared.getMainData()
        XCTAssertEqual(qBitData.shared.consecutiveFailures, 0)
        XCTAssertEqual(qBitData.shared.connectionStatus, .connected)
        XCTAssertEqual(qBitData.shared.rid, 77)

        mockClient.errorToThrow = URLError(.cancelled)
        await qBitData.shared.getMainData()
        XCTAssertEqual(qBitData.shared.consecutiveFailures, 0)
        XCTAssertEqual(qBitData.shared.connectionStatus, .connected)
        XCTAssertEqual(qBitData.shared.rid, 77)
    }
    
    @MainActor
    func test_getMainData_preventsConcurrentFetches() async {
        let mockClient = MockDelayClient()
        mockClient.delayNanoseconds = 100_000_000 // 100ms
        ServersHelper.shared.client = mockClient
        ServersHelper.shared.isLoggedIn = true
        
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                await qBitData.shared.getMainData()
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 20_000_000) // Sleep 20ms
                await qBitData.shared.getMainData()
            }
            await group.waitForAll()
        }
        
        XCTAssertEqual(mockClient.fetchCount, 1)
        
        await qBitData.shared.getMainData()
        XCTAssertEqual(mockClient.fetchCount, 2)
    }
    
    private class MockUnauthorizedClient: MockTorrentClient {
        override func getMainData(rid: Int = 0) async throws -> MainData {
            throw NetworkError.unauthorized
        }
    }
    
    @MainActor
    func test_getMainData_onUnauthorizedError_triggersSilentReauthentication() async {
        let mockClient = MockUnauthorizedClient()
        ServersHelper.shared.client = mockClient
        ServersHelper.shared.isLoggedIn = true
        
        let testServer = Server(
            id: "test-auth-id",
            name: "Test Server",
            url: "http://127.0.0.1",
            username: "admin",
            password: "password",
            basicAuth: nil
        )
        ServersHelper.shared.servers = [testServer]
        ServersHelper.shared.activeServerId = testServer.id
        ServersHelper.shared.reauthAttemptCount = 0
        
        await qBitData.shared.getMainData()
        
        XCTAssertEqual(ServersHelper.shared.reauthAttemptCount, 1)
    }
    
    @MainActor
    func test_getMainData_onFirstNonAuthFailure_doesNotTriggerRefreshClient() async {
        let mockClient = MockDelayClient()
        mockClient.shouldThrow = true
        ServersHelper.shared.client = mockClient
        ServersHelper.shared.isLoggedIn = true
        qBitData.shared.connectionStatus = .connected
        
        let testServer = Server(
            id: "test-refresh-id",
            name: "Test Server",
            url: "http://127.0.0.1",
            username: "admin",
            password: "password",
            basicAuth: nil
        )
        ServersHelper.shared.servers = [testServer]
        ServersHelper.shared.activeServerId = testServer.id
        ServersHelper.shared.refreshClientCallCount = 0
        
        await qBitData.shared.getMainData()
        
        XCTAssertEqual(ServersHelper.shared.refreshClientCallCount, 0)
        XCTAssertEqual(qBitData.shared.connectionStatus, .connected)
    }
    
    @MainActor
    func test_getMainData_onSecondNonAuthFailure_triggersRefreshClient() async {
        let mockClient = MockDelayClient()
        mockClient.shouldThrow = true
        ServersHelper.shared.client = mockClient
        ServersHelper.shared.isLoggedIn = true
        qBitData.shared.connectionStatus = .offline
        
        let testServer = Server(
            id: "test-refresh-id",
            name: "Test Server",
            url: "http://127.0.0.1",
            username: "admin",
            password: "password",
            basicAuth: nil
        )
        ServersHelper.shared.servers = [testServer]
        ServersHelper.shared.activeServerId = testServer.id
        ServersHelper.shared.refreshClientCallCount = 0
        
        await qBitData.shared.getMainData()
        
        XCTAssertEqual(ServersHelper.shared.refreshClientCallCount, 1)
    }
}
