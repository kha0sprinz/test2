import SwiftUI
import AVKit

/// Vollbild-Player auf Basis des System-Players (Siri-Remote, Untertitel- und Audiomenü inklusive).
struct PlayerView: UIViewControllerRepresentable {
    let request: PlayerRequest

    func makeCoordinator() -> Coordinator { Coordinator(request: request) }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let asset: AVURLAsset
        if request.headers.isEmpty {
            asset = AVURLAsset(url: request.url)
        } else {
            asset = AVURLAsset(url: request.url, options: ["AVURLAssetHTTPHeaderFieldsKey": request.headers])
        }
        let item = AVPlayerItem(asset: asset)

        let title = AVMutableMetadataItem()
        title.identifier = .commonIdentifierTitle
        title.value = request.title as NSString
        title.extendedLanguageTag = "und"
        item.externalMetadata = [title]

        let player = AVPlayer(playerItem: item)
        let controller = AVPlayerViewController()
        controller.player = player
        #if os(tvOS) || os(visionOS)
        controller.appliesPreferredDisplayCriteriaAutomatically = true
        #endif
        context.coordinator.attach(player)
        if request.startAt > 5 {
            player.seek(to: CMTime(seconds: request.startAt, preferredTimescale: 600))
        }
        player.play()
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ uiViewController: AVPlayerViewController, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class Coordinator {
        private let request: PlayerRequest
        private var player: AVPlayer?
        private var observer: Any?

        init(request: PlayerRequest) { self.request = request }

        func attach(_ player: AVPlayer) {
            self.player = player
            observer = player.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 15, preferredTimescale: 1),
                queue: .main
            ) { [weak self] _ in self?.report() }
        }

        private func report() {
            guard let player, let callback = request.onProgress else { return }
            let position = player.currentTime().seconds
            let duration = player.currentItem?.duration.seconds ?? 0
            guard position.isFinite else { return }
            callback(position, duration.isFinite ? duration : 0)
        }

        func stop() {
            report()
            if let observer { player?.removeTimeObserver(observer) }
            observer = nil
            player?.pause()
            player = nil
        }
    }
}
