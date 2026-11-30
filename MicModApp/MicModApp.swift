```swift
import SwiftUI
import AVFoundation
import CoreAudioKit

@main
struct MicModStandaloneApp: App {
    @StateObject private var hostEngine = StandaloneMicHost()

    var body: some Scene {
        WindowGroup {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Text("MICMOD STUDIO — iPAD 9 AUv3 HOST")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white.opacity(0.85))

                    Spacer()

                    if !hostEngine.headphonesConnected {
                        Label("Plug in headphones to monitor live mic safely", systemImage: "headphones")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.yellow)
                    }

                    Button(hostEngine.isMonitoring ? "STOP LIVE MIC" : "MONITOR iPAD MIC") {
                        hostEngine.toggleMonitor()
                    }
                    .buttonStyle(RackPillButton(active: hostEngine.isMonitoring, tint: .green))
                    .disabled(!hostEngine.headphonesConnected && !hostEngine.isMonitoring)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color.black)

                if let au = hostEngine.audioUnit {
                    StandaloneAUViewWrapper(audioUnit: au)
                } else {
                    Spacer()
                    ProgressView("Initializing MicMod AUv3 Engine...")
                        .foregroundColor(.white)
                    Spacer()
                }
            }
            .background(Color(red: 0.10, green: 0.11, blue: 0.13).ignoresSafeArea())
        }
    }
}

struct StandaloneAUViewWrapper: UIViewControllerRepresentable {
    let audioUnit: MicModAudioUnit

    func makeUIViewController(context: Context) -> AudioUnitViewController {
        let vc = AudioUnitViewController()
        vc.attachExistingAudioUnit(audioUnit)
        return vc
    }

    func updateUIViewController(_ uiViewController: AudioUnitViewController, context: Context) {}
}

final class StandaloneMicHost: ObservableObject {
    @Published var audioUnit: MicModAudioUnit?
    @Published var isMonitoring = false
    @Published var headphonesConnected = false

    private let engine = AVAudioEngine()
    private var avAudioUnit: AVAudioUnit?

    init() {
        checkAudioRoute()
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            self?.checkAudioRoute()
        }
        setupAudioUnit()
    }

    private func checkAudioRoute() {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        headphonesConnected = outputs.contains {
            $0.portType == .headphones || $0.portType == .bluetoothA2DP || $0.portType == .usbAudio
        }
        if !headphonesConnected && isMonitoring {
            stopMonitor()
        }
    }

    private func setupAudioUnit() {
        let desc = AudioComponentDescription(
            componentType: 0x61756678,
            componentSubType: 0x6d636d6d,
            componentManufacturer: 0x416e7472,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        AUAudioUnit.registerSubclass(
            MicModAudioUnit.self,
            as: desc,
            name: "Studio: MicMod",
            version: 67072
        )
        AVAudioUnit.instantiate(with: desc, options: []) { [weak self] unit, _ in
            DispatchQueue.main.async {
                self?.avAudioUnit = unit
                self?.audioUnit = unit?.auAudioUnit as? MicModAudioUnit
            }
        }
    }

    func toggleMonitor() {
        if isMonitoring {
            stopMonitor()
        } else {
            startMonitor()
        }
    }

    private func startMonitor() {
        guard headphonesConnected, let auNode = avAudioUnit else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.allowBluetoothA2DP])
            try session.setPreferredIOBufferDuration(0.005)
            try session.setActive(true)

            let input = engine.inputNode
            let hwFormat = input.outputFormat(forBus: 0)
            engine.attach(auNode)
            engine.connect(input, to: auNode, format: hwFormat)
            engine.connect(auNode, to: engine.mainMixerNode, format: hwFormat)
            try engine.start()
            isMonitoring = true
        } catch {
            isMonitoring = false
        }
    }

    private func stopMonitor() {
        engine.stop()
        if let auNode = avAudioUnit {
            engine.disconnectNodeInput(auNode)
            engine.disconnectNodeOutput(auNode)
            engine.detach(auNode)
        }
        isMonitoring = false
    }
}
