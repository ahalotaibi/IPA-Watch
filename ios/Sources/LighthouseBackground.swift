import SwiftUI
import AVFoundation
import UIKit

@MainActor
final class LighthouseVideoLooper: ObservableObject {
    static let shared = LighthouseVideoLooper()
    let player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private(set) var isReady = false

    private init() {
        guard let url = Bundle.main.url(forResource: "lighthouse-loop", withExtension: "mp4") else {
            player = nil
            return
        }
        let item = AVPlayerItem(url: url)
        let queuePlayer = AVQueuePlayer()
        queuePlayer.isMuted = true
        queuePlayer.actionAtItemEnd = .none
        queuePlayer.automaticallyWaitsToMinimizeStalling = false
        looper = AVPlayerLooper(player: queuePlayer, templateItem: item)
        player = queuePlayer
        isReady = true
    }

    func play() {
        guard let player, player.rate == 0 else { return }
        player.play()
    }

    func pause() {
        player?.pause()
    }
}

struct LighthouseBackground: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var looper = LighthouseVideoLooper.shared

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // Keep the still visible under the video, including in Reduce Motion.
                Color(red: 0.02, green: 0.035, blue: 0.06)
                Image("lighthouse-background")
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()

                if !reduceMotion, looper.isReady {
                    LighthouseVideoLayer(player: looper.player)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .opacity(scenePhase == .active ? 1 : 0)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { updatePlayback() }
        .onChange(of: scenePhase) { _ in updatePlayback() }
        .onChange(of: reduceMotion) { _ in updatePlayback() }
        .onDisappear { looper.pause() }
    }

    private func updatePlayback() {
        if reduceMotion || scenePhase != .active {
            looper.pause()
        } else {
            looper.play()
        }
    }
}

private struct LighthouseVideoLayer: UIViewRepresentable {
    let player: AVQueuePlayer?

    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.playerLayer.videoGravity = .resizeAspectFill
        view.playerLayer.player = player
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: PlayerLayerView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }
}

private final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}
