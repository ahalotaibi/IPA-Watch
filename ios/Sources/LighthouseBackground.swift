import SwiftUI
import AVFoundation
import UIKit

@MainActor
final class LighthouseVideoLooper: ObservableObject {
    static let shared = LighthouseVideoLooper()
    private let videoURL = Bundle.main.url(forResource: "lighthouse-loop", withExtension: "mp4")
    private var player: AVQueuePlayer?
    private var renderLayer: AVPlayerLayer?
    private var looper: AVPlayerLooper?
    private var stalledObserver: NSObjectProtocol?
    private var wantsPlayback = false
    private var hosts: [WeakHost] = []
    var isReady: Bool { videoURL != nil }

    private final class WeakHost {
        weak var view: LighthousePlayerHost?
        init(_ view: LighthousePlayerHost) { self.view = view }
    }

    private init() {
        stalledObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemPlaybackStalled, object: nil, queue: .main
        ) { [weak self] notification in
            guard let stalledItem = notification.object as? AVPlayerItem else { return }
            Task { @MainActor [weak self] in
                guard let self, self.player?.currentItem === stalledItem else { return }
                self.resumeIfNeeded()
            }
        }
    }

    func play() {
        wantsPlayback = true
        attachToVisibleHost()
    }

    func pause() {
        wantsPlayback = false
        // A suspended iOS scene can leave the queue advancing while its
        // layer still shows a stale frame. Recreate both on the next active
        // scene instead of trusting the pre-background playback status.
        renderLayer?.removeFromSuperlayer()
        renderLayer?.player = nil
        renderLayer = nil
        player?.pause()
        looper?.disableLooping()
        player?.removeAllItems()
        looper = nil
        player = nil
    }

    private func makePipelineIfNeeded() {
        guard player == nil, let videoURL else { return }
        let queue = AVQueuePlayer()
        queue.isMuted = true
        queue.actionAtItemEnd = .none
        queue.automaticallyWaitsToMinimizeStalling = false
        looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: videoURL))
        let layer = AVPlayerLayer(player: queue)
        layer.videoGravity = .resizeAspectFill
        renderLayer = layer
        player = queue
    }

    fileprivate func mount(_ host: LighthousePlayerHost) {
        hosts.removeAll { $0.view == nil || $0.view === host }
        hosts.append(WeakHost(host))
        attachToVisibleHost()
    }

    fileprivate func unmount(_ host: LighthousePlayerHost) {
        hosts.removeAll { $0.view == nil || $0.view === host }
        if renderLayer?.superlayer === host.layer { attachToVisibleHost() }
    }

    fileprivate func layout(in host: LighthousePlayerHost) {
        guard let renderLayer, renderLayer.superlayer === host.layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        renderLayer.frame = host.bounds
        CATransaction.commit()
    }

    private func attachToVisibleHost() {
        hosts.removeAll { $0.view?.window == nil }
        guard wantsPlayback, let active = hosts.last?.view else {
            renderLayer?.removeFromSuperlayer()
            player?.pause()
            return
        }
        makePipelineIfNeeded()
        guard let renderLayer else { return }
        // Use one layer across tab/locale changes while the scene is active.
        if renderLayer.superlayer !== active.layer {
            renderLayer.removeFromSuperlayer()
            active.layer.addSublayer(renderLayer)
        }
        layout(in: active)
        resumeIfNeeded()
    }

    private func resumeIfNeeded() {
        guard wantsPlayback, renderLayer?.superlayer != nil, let player,
              player.timeControlStatus != .playing else { return }
        player.playImmediately(atRate: 1)
    }
}

struct LighthouseBackground: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    var stillOnly = false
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

                if !stillOnly, !reduceMotion, looper.isReady {
                    LighthouseVideoLayer()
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
    }
}

private struct LighthouseVideoLayer: UIViewRepresentable {
    func makeUIView(context: Context) -> LighthousePlayerHost {
        let view = LighthousePlayerHost()
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: LighthousePlayerHost, context: Context) {}

    static func dismantleUIView(_ uiView: LighthousePlayerHost, coordinator: ()) {
        LighthouseVideoLooper.shared.unmount(uiView)
    }
}

fileprivate final class LighthousePlayerHost: UIView {
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { LighthouseVideoLooper.shared.unmount(self) }
        else { LighthouseVideoLooper.shared.mount(self) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        LighthouseVideoLooper.shared.layout(in: self)
    }
}
