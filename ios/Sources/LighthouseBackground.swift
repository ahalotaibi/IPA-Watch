import SwiftUI
import AVFoundation
import UIKit

struct LighthouseBackground: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    var stillOnly = false

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color(red: 0.02, green: 0.035, blue: 0.06)
                Image("lighthouse-background")
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()

                if !stillOnly && !reduceMotion {
                    LighthouseVideoLayer(active: scenePhase == .active)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct LighthouseVideoLayer: UIViewRepresentable {
    let active: Bool

    func makeUIView(context: Context) -> LighthousePlayerHost {
        LighthousePlayerHost()
    }

    func updateUIView(_ view: LighthousePlayerHost, context: Context) {
        view.setActive(active)
    }

    static func dismantleUIView(_ view: LighthousePlayerHost, coordinator: ()) {
        view.setActive(false)
    }
}

@MainActor
private final class LighthousePlayerHost: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    private var queue: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var active = false
    private var videoLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        reconcilePlayback()
    }

    func setActive(_ value: Bool) {
        active = value
        reconcilePlayback()
    }

    private func reconcilePlayback() {
        guard active, window != nil else {
            // A fresh queue on foreground avoids keeping a stale frame.
            videoLayer.player = nil
            queue?.pause()
            looper?.disableLooping()
            queue?.removeAllItems()
            looper = nil
            queue = nil
            return
        }

        if let queue {
            if queue.rate == 0 { queue.play() }
            return
        }

        guard let url = Bundle.main.url(forResource: "lighthouse-loop", withExtension: "mp4") else { return }
        let player = AVQueuePlayer()
        player.isMuted = true
        videoLayer.videoGravity = .resizeAspectFill
        queue = player
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        // Bind video directly to this visible view's backing layer. A shared
        // AVPlayerLayer can otherwise be taken by another navigation surface.
        videoLayer.player = player
        player.play()
    }
}
