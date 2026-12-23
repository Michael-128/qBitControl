import XCTest
@testable import qBitManager

final class TorrentDetailsViewModelTests: XCTestCase {
    private func makeTorrent(progress: Float, state: String, eta: Int) -> Torrent {
        var torrent = Torrent(hash: "test-hash")
        torrent.progress = progress
        torrent.state = state
        torrent.eta = eta
        return torrent
    }

    @MainActor
    func testGetETA_WhenDownloadingWithFiniteETA_ReturnsFormattedTime() {
        let torrent = makeTorrent(progress: 0.5, state: "downloading", eta: 3660)
        let viewModel = TorrentDetailsViewModel(torrent: torrent, client: MockTorrentClient())

        XCTAssertEqual(viewModel.getETA(), "1h 1m")
    }

    @MainActor
    func testGetETA_WhenSeedingWithFiniteETA_ReturnsRemainingSeedTime() {
        let uploadingTorrent = makeTorrent(progress: 1.0, state: "uploading", eta: 1_209_600)
        let uploadingVM = TorrentDetailsViewModel(torrent: uploadingTorrent, client: MockTorrentClient())
        XCTAssertEqual(uploadingVM.getETA(), "14d 0h")

        let stalledUpTorrent = makeTorrent(progress: 1.0, state: "stalledUP", eta: 90_000)
        let stalledUpVM = TorrentDetailsViewModel(torrent: stalledUpTorrent, client: MockTorrentClient())
        XCTAssertEqual(stalledUpVM.getETA(), "1d 1h")
    }

    @MainActor
    func testGetETA_WhenInfiniteOrNonPositive_ReturnsDash() {
        for eta in [TorrentDetailsViewModel.maxETA, 0, -1] {
            let downloadingVM = TorrentDetailsViewModel(
                torrent: makeTorrent(progress: 0.5, state: "downloading", eta: eta),
                client: MockTorrentClient()
            )
            XCTAssertEqual(downloadingVM.getETA(), "-")

            let seedingVM = TorrentDetailsViewModel(
                torrent: makeTorrent(progress: 1.0, state: "uploading", eta: eta),
                client: MockTorrentClient()
            )
            XCTAssertEqual(seedingVM.getETA(), "-")
        }
    }

    @MainActor
    func testGetETA_WhenPaused_ReturnsDash() {
        for state in ["pausedUP", "stoppedUP", "pausedDL"] {
            let progress: Float = state == "pausedDL" ? 0.5 : 1.0
            let viewModel = TorrentDetailsViewModel(
                torrent: makeTorrent(progress: progress, state: state, eta: 3600),
                client: MockTorrentClient()
            )
            XCTAssertEqual(viewModel.getETA(), "-")
        }
    }
}
