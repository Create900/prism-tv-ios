import AVFoundation
import AVKit
import SwiftUI
import UIKit

public struct VideoSurfaceView: UIViewRepresentable {
    private let engine: any PlayerEngineProtocol
    private let aspectMode: PlayerAspectMode

    public init(engine: any PlayerEngineProtocol, aspectMode: PlayerAspectMode) {
        self.engine = engine
        self.aspectMode = aspectMode
    }

    public func makeUIView(context: Context) -> PlayerLayerContainerView {
        let container = PlayerLayerContainerView()
        container.backgroundColor = .black
        bindEngine(to: container)
        return container
    }

    public func updateUIView(_ uiView: PlayerLayerContainerView, context: Context) {
        uiView.playerLayer.videoGravity = aspectMode.videoGravity
        bindEngine(to: uiView)
    }

    private func bindEngine(to container: PlayerLayerContainerView) {
        if let hybrid = engine as? HybridPlayerEngine {
            container.vlcSurfaceView.isHidden = (hybrid.activeBackend != .vlcKit)
            container.ksSurfaceView.isHidden = (hybrid.activeBackend != .ksPlayer)
            hybrid.onBackendSwitch = { [weak container, weak hybrid] in
                guard let container, let hybrid else { return }
                hybrid.attach(
                    playerLayer: container.playerLayer,
                    vlcSurfaceView: container.vlcSurfaceView,
                    ksSurfaceView: container.ksSurfaceView
                )
            }
            hybrid.attach(
                playerLayer: container.playerLayer,
                vlcSurfaceView: container.vlcSurfaceView,
                ksSurfaceView: container.ksSurfaceView
            )
        } else if let avEngine = engine as? AVPlayerEngine {
            container.vlcSurfaceView.isHidden = true
            container.ksSurfaceView.isHidden = true
            if container.playerLayer.player !== avEngine.player {
                avEngine.attachPlayerLayer(container.playerLayer)
            }
        }
    }
}

public final class PlayerLayerContainerView: UIView {
    public let vlcSurfaceView: UIView = {
        let view = UIView()
        view.backgroundColor = .clear
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.isHidden = true
        return view
    }()

    public let ksSurfaceView: UIView = {
        let view = UIView()
        view.backgroundColor = .clear
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.isHidden = true
        return view
    }()

    public override init(frame: CGRect) {
        super.init(frame: frame)
        vlcSurfaceView.frame = bounds
        ksSurfaceView.frame = bounds
        addSubview(vlcSurfaceView)
        addSubview(ksSurfaceView)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        vlcSurfaceView.frame = bounds
        ksSurfaceView.frame = bounds
        addSubview(vlcSurfaceView)
        addSubview(ksSurfaceView)
    }

    public override static var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    public var playerLayer: AVPlayerLayer {
        guard let casted = layer as? AVPlayerLayer else {
            fatalError("Expected AVPlayerLayer backing layer")
        }
        return casted
    }
}

public struct AirPlayRouteButton: UIViewRepresentable {
    public init() {}

    public func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = .white
        picker.activeTintColor = UIColor(red: 0.667, green: 0.78, blue: 1.0, alpha: 1.0)
        picker.prioritizesVideoDevices = true
        return picker
    }

    public func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        // AVRoutePickerView manages active AirPlay route state automatically.
    }
}
