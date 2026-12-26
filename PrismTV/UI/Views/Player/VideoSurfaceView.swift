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
        if uiView.playerLayer.videoGravity != aspectMode.videoGravity {
            uiView.playerLayer.videoGravity = aspectMode.videoGravity
        }
        bindEngine(to: uiView)
    }

    private func bindEngine(to container: PlayerLayerContainerView) {
        if let hybrid = engine as? HybridPlayerEngine {
            let hideVLC = (hybrid.activeBackend != .vlcKit)
            let hideKS = (hybrid.activeBackend != .ksPlayer)
            if container.vlcSurfaceView.isHidden != hideVLC {
                container.vlcSurfaceView.isHidden = hideVLC
            }
            if container.ksSurfaceView.isHidden != hideKS {
                container.ksSurfaceView.isHidden = hideKS
            }
            hybrid.onBackendSwitch = { [weak container, weak hybrid] in
                guard let container, let hybrid else { return }
                hybrid.attach(
                    playerLayer: container.playerLayer,
                    vlcSurfaceView: container.vlcSurfaceView,
                    ksSurfaceView: container.ksSurfaceView
                )
            }
            container.onBoundsSizeChange = { [weak hybrid] _ in
                hybrid?.reapplyAspectMode()
            }
            hybrid.attach(
                playerLayer: container.playerLayer,
                vlcSurfaceView: container.vlcSurfaceView,
                ksSurfaceView: container.ksSurfaceView
            )
        } else if let avEngine = engine as? AVPlayerEngine {
            if !container.vlcSurfaceView.isHidden {
                container.vlcSurfaceView.isHidden = true
            }
            if !container.ksSurfaceView.isHidden {
                container.ksSurfaceView.isHidden = true
            }
            if container.playerLayer.player !== avEngine.player {
                avEngine.attachPlayerLayer(container.playerLayer)
            }
        }
    }
}

public final class PlayerLayerContainerView: UIView {
    public var onBoundsSizeChange: (@MainActor (CGSize) -> Void)?
    private var lastBoundsSize: CGSize = .zero

    public let vlcSurfaceView: UIView = {
        let view = UIView()
        view.backgroundColor = .clear
        view.isHidden = true
        return view
    }()

    public let ksSurfaceView: UIView = {
        let view = UIView()
        view.backgroundColor = .clear
        view.isHidden = true
        return view
    }()

    public override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        addSubview(vlcSurfaceView)
        addSubview(ksSurfaceView)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        clipsToBounds = true
        addSubview(vlcSurfaceView)
        addSubview(ksSurfaceView)
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        vlcSurfaceView.bounds = bounds
        vlcSurfaceView.center = CGPoint(x: bounds.midX, y: bounds.midY)
        ksSurfaceView.frame = bounds
        if bounds.size != lastBoundsSize {
            lastBoundsSize = bounds.size
            onBoundsSizeChange?(bounds.size)
        }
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
