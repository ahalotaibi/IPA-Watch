import SwiftUI
import AVFoundation
import UIKit
import QuartzCore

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
    private var displayObservation: NSKeyValueObservation?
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
            displayObservation = nil
            videoLayer.removeAnimation(forKey: "lighthouse-reveal")
            setVideoOpacity(0)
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
        setVideoOpacity(0)
        videoLayer.player = player
        // The still picture underneath stays visible while AVFoundation decodes.
        displayObservation = videoLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] _, change in
            guard change.newValue == true else { return }
            Task { @MainActor [weak self] in
                self?.revealReadyVideo()
            }
        }
        player.play()
    }

    private func setVideoOpacity(_ opacity: Float) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        videoLayer.opacity = opacity
        CATransaction.commit()
    }

    private func revealReadyVideo() {
        guard active, window != nil, queue != nil, videoLayer.isReadyForDisplay,
              videoLayer.opacity == 0 else { return }
        setVideoOpacity(1)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.24
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        videoLayer.add(fade, forKey: "lighthouse-reveal")
    }
}
