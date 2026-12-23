import XCTest
@testable import qBitManager

final class TorrentAddViewModelTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        if let tempDir = tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
        super.tearDown()
    }

    @MainActor
    private func waitUntil(_ description: String, timeout: TimeInterval = 2.0, _ condition: @escaping () -> Bool) async {
        let start = Date()
        while !condition() {
            if Date().timeIntervalSince(start) > timeout {
                XCTFail("Timed out waiting for: \(description)")
                return
            }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    @MainActor
    func testCheckTorrentType_CalledAgainAfterFileSelection_PreservesSelectedFiles() async throws {
        let fileURL = tempDir.appendingPathComponent("ubuntu.torrent")
        let expectedData = Data("d8:announce10:http://exee".utf8)
        try expectedData.write(to: fileURL)

        let viewModel = TorrentAddViewModel(torrentUrls: [], client: MockTorrentClient())
        viewModel.checkTorrentType()
        viewModel.handleTorrentFile(fileURL: fileURL)

        await waitUntil("file finishes loading") { !viewModel.isFileLoading }

        XCTAssertEqual(viewModel.fileNames, ["ubuntu.torrent"])
        XCTAssertEqual(viewModel.fileContent["ubuntu.torrent"], expectedData)

        // Simulates returning from Category/Tags/Limits NavigationLink triggering onAppear again
        viewModel.checkTorrentType()

        XCTAssertEqual(viewModel.fileNames, ["ubuntu.torrent"])
        XCTAssertEqual(viewModel.fileContent["ubuntu.torrent"], expectedData)
    }

    @MainActor
    func testHandleTorrentFile_NonSecurityScopedLocalFile_LoadsDataAndClearsLoadingState() async throws {
        let fileURL = tempDir.appendingPathComponent("debian.torrent")
        let expectedData = Data("torrent-binary-payload".utf8)
        try expectedData.write(to: fileURL)

        let viewModel = TorrentAddViewModel(torrentUrls: [], client: MockTorrentClient())
        viewModel.handleTorrentFile(fileURL: fileURL)

        await waitUntil("local file loads") { !viewModel.isFileLoading }

        XCTAssertFalse(viewModel.isFileLoading)
        XCTAssertEqual(viewModel.fileNames, ["debian.torrent"])
        XCTAssertEqual(viewModel.fileContent["debian.torrent"], expectedData)
        XCTAssertNil(viewModel.activeError)
    }

    @MainActor
    func testHandleTorrentFile_UppercaseTorrentExtension_IsAccepted() async throws {
        let fileURL = tempDir.appendingPathComponent("ARCHIVE.TORRENT")
        let expectedData = Data("uppercase-ext-data".utf8)
        try expectedData.write(to: fileURL)

        let viewModel = TorrentAddViewModel(torrentUrls: [], client: MockTorrentClient())
        viewModel.handleTorrentFile(fileURL: fileURL)

        await waitUntil("uppercase torrent file loads") { !viewModel.isFileLoading }

        XCTAssertEqual(viewModel.fileNames, ["ARCHIVE.TORRENT"])
        XCTAssertEqual(viewModel.fileContent["ARCHIVE.TORRENT"], expectedData)
    }

    @MainActor
    func testHandleTorrentFile_NonTorrentExtension_IsIgnoredWithoutStuckLoading() async throws {
        let fileURL = tempDir.appendingPathComponent("notes.txt")
        try Data("plain text".utf8).write(to: fileURL)

        let viewModel = TorrentAddViewModel(torrentUrls: [], client: MockTorrentClient())
        viewModel.handleTorrentFile(fileURL: fileURL)

        XCTAssertFalse(viewModel.isFileLoading)
        XCTAssertTrue(viewModel.fileNames.isEmpty)
        XCTAssertTrue(viewModel.fileContent.isEmpty)
    }

    @MainActor
    func testHandleTorrentFile_MissingLocalFile_ClearsFilenameSetsErrorAndClearsLoading() async {
        let missingURL = tempDir.appendingPathComponent("missing.torrent")

        let viewModel = TorrentAddViewModel(torrentUrls: [], client: MockTorrentClient())
        viewModel.handleTorrentFile(fileURL: missingURL)

        await waitUntil("missing file error resolves") { !viewModel.isFileLoading }

        XCTAssertFalse(viewModel.isFileLoading)
        XCTAssertTrue(viewModel.fileNames.isEmpty)
        if case .invalidFileOrMagnet = viewModel.activeError {
            // expected
        } else {
            XCTFail("Expected .invalidFileOrMagnet, got \(String(describing: viewModel.activeError))")
        }
    }
}
