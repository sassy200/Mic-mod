import CoreAudioKit
import SwiftUI

public typealias FloatBinding = Binding<Float>

public final class AudioUnitViewController: AUViewController, AUAudioUnitFactory {
    private var audioUnit: MicModAudioUnit?
    private var hostingController: UIHostingController<MicModRootView>?

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.10, green: 0.11, blue: 0.13, alpha: 1.0)
        if let au = audioUnit {
            embedUI(for: au)
        }
    }

    public func createAudioUnit(with componentDescription: AudioComponentDescription) throws -> AUAudioUnit {
        let au = try MicModAudioUnit(componentDescription: componentDescription, options: [])
        self.audioUnit = au
        DispatchQueue.main.async { [weak self] in
            if self?.isViewLoaded == true {
                self?.embedUI(for: au)
            }
        }
        return au
    }

    public func attachExistingAudioUnit(_ au: MicModAudioUnit) {
        self.audioUnit = au
        if isViewLoaded {
            embedUI(for: au)
        }
    }

    private func embedUI(for au: MicModAudioUnit) {
        guard hostingController == nil else { return }
        let root = MicModRootView(audioUnit: au)
        let hc = UIHostingController(rootView: root)
        hc.view.backgroundColor = .clear
        hc.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(hc)
        view.addSubview(hc.view)
        NSLayoutConstraint.activate([
            hc.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hc.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hc.view.topAnchor.constraint(equalTo: view.topAnchor),
            hc.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        hc.didMove(toParent: self)
        self.hostingController = hc
    }
}

struct MicModRootView: View {
    let audioUnit: MicModAudioUnit

    @State private var inputGain: Float = 0
    @State private var sourceMic: Int = 1
    @State private var sourceLowCut: Int = 0
    @State private var sourcePattern: Int = 0
    @State private var sourceProximity: Float = 6.0

    @State private var modeledMic: Int = 1
    @State private var modeledLowCut: Int = 0
    @State private var modeledPattern: Int = 1
    @State private var modeledProximity: Float = 4.0

    @State private var preserveBass: Bool = false
    @State private var preserveTreble: Bool = false
    @State private var tubeDrive: Float = 25.0
    @State private var outputGain: Float = 0.0
    @State private var autoGain: Bool = true
    @State private var bypass: Bool = false

    @State private var inPeak: Float = 0
    @State private var outPeak: Float = 0
    @State private var curveTick: Int = 0
    @State private var showingSourceMenu = false
    @State private var showingModeledMenu = false

    private let meterTimer = Timer.publish(every: 1.0 / 30.0, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(red: 0.11, green: 0.12, blue: 0.14).ignoresSafeArea()

                if geo.size.height < 280 {
                    compactTileView
                } else {
                    fullDetailsView
                }

                if showingSourceMenu {
                    micSelectorOverlay(
                        title: "SELECT SOURCE MIC",
                        names: audioUnit.kernelAdapter.sourceMicNames(),
                        selectedIndex: sourceMic,
                        onSelect: { idx in
                            sourceMic = idx
                            setParam(.sourceMic, Float(idx))
                            showingSourceMenu = false
                        },
                        onClose: { showingSourceMenu = false }
                    )
                }

                if showingModeledMenu {
                    micSelectorOverlay(
                        title: "SELECT MODELED STUDIO MIC",
                        names: audioUnit.kernelAdapter.modeledMicNames(),
                        selectedIndex: modeledMic,
                        onSelect: { idx in
                            modeledMic = idx
                            setParam(.modeledMic, Float(idx))
                            showingModeledMenu = false
                        },
                        onClose: { showingModeledMenu = false }
                    )
                }
            }
        }
        .onAppear(perform: syncFromTree)
        .onReceive(meterTimer) { _ in
            inPeak = audioUnit.kernelAdapter.inputPeak
            outPeak = audioUnit.kernelAdapter.outputPeak
        }
    }

    private var compactTileView: some View {
        let modNames = audioUnit.kernelAdapter.modeledMicNames()
        let activeName = modNames.indices.contains(modeledMic) ? modNames[modeledMic] : "C-800G"

        return HStack(spacing: 14) {
            HStack(spacing: 6) {
                Button("<") { stepModeledMic(-1) }
                    .buttonStyle(RackPillButton(active: false))
                Text(activeName)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Button(">") { stepModeledMic(1) }
                    .buttonStyle(RackPillButton(active: false))
            }

            StudioRotaryKnob(title: "PROXIMITY", value: makeBinding(.modeledProximity, $modeledProximity), range: 1...36, defaultValue: 4, unit: "in", size: 42)
            StudioRotaryKnob(title: "TUBE", value: makeBinding(.tubeDrive, $tubeDrive), range: 0...100, defaultValue: 25, unit: "%", size: 42)
            PeakMeterBar(level: outPeak).frame(width: 10, height: 54)
        }
        .padding(.horizontal, 12)
    }

    private var fullDetailsView: some View {
        let srcNames = audioUnit.kernelAdapter.sourceMicNames()
        let modNames = audioUnit.kernelAdapter.modeledMicNames()
        let modCats = audioUnit.kernelAdapter.modeledMicCategories()

        return VStack(spacing: 8) {
            HStack(spacing: 10) {
                // SOURCE MIC column
                VStack(spacing: 8) {
                    Text("SOURCE MIC")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundColor(.cyan)

                    HStack(spacing: 4) {
                        Button("<") { stepSourceMic(-1) }.buttonStyle(RackPillButton(active: false))
                        Button(srcNames.indices.contains(sourceMic) ? srcNames[sourceMic] : "iPad 9 Mic") {
                            showingSourceMenu = true
                        }
                        .buttonStyle(RackDropdownButton())
                        Button(">") { stepSourceMic(1) }.buttonStyle(RackPillButton(active: false))
                    }

                    segmentedRow(title: "Low-Cut", labels: ["Flat", "75", "80", "100", "150"], selection: sourceLowCut) { idx in
                        sourceLowCut = idx
                        setParam(.sourceLowCut, Float(idx))
                    }

                    patternRow(
                        selection: sourcePattern,
                        mask: audioUnit.kernelAdapter.allowedPatternsMask(forSourceMic: sourceMic)
                    ) { idx in
                        sourcePattern = idx
                        setParam(.sourcePattern, Float(idx))
                    }

                    StudioRotaryKnob(
                        title: "PROXIMITY",
                        value: makeBinding(.sourceProximity, $sourceProximity),
                        range: 1...36, defaultValue: 6.0, unit: "in",
                        accentColor: .cyan
                    )
                }
                .padding(10)
                .background(Color.white.opacity(0.04))
                .cornerRadius(8)
                .frame(maxWidth: .infinity)

                // CENTER column
                VStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Button("iPad 9 Mic") { sourceMic = 1; sourcePattern = 0; setParam(.sourceMic, 1); setParam(.sourcePattern, 0) }
                            .buttonStyle(RackPillButton(active: sourceMic == 1, tint: .cyan))
                        Button("Headset") { sourceMic = 2; sourcePattern = 0; setParam(.sourceMic, 2); setParam(.sourcePattern, 0) }
                            .buttonStyle(RackPillButton(active: sourceMic == 2, tint: .cyan))
                        Button("Condenser") { sourceMic = 3; sourcePattern = 1; setParam(.sourceMic, 3); setParam(.sourcePattern, 1) }
                            .buttonStyle(RackPillButton(active: sourceMic == 3, tint: .cyan))
                    }

                    FrequencyCurveView(adapter: audioUnit.kernelAdapter, refreshToken: curveTick)
                }
                .frame(maxWidth: .infinity)

                // MODELED MIC column
                VStack(spacing: 8) {
                    Text("MODELED MIC")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundColor(.orange)

                    HStack(spacing: 4) {
                        Button("<") { stepModeledMic(-1) }.buttonStyle(RackPillButton(active: false))
                        Button(modNames.indices.contains(modeledMic) ? modNames[modeledMic] : "C-800G") {
                            showingModeledMenu = true
                        }
                        .buttonStyle(RackDropdownButton())
                        Button(">") { stepModeledMic(1) }.buttonStyle(RackPillButton(active: false))
                    }

                    HStack(spacing: 12) {
                        VectorMicGraphic(category: modCats.indices.contains(modeledMic) ? modCats[modeledMic] : "Tube")

                        VStack(spacing: 6) {
                            segmentedRow(title: "Low-Cut", labels: ["Flat", "40", "80", "100", "160"], selection: modeledLowCut) { idx in
                                modeledLowCut = idx
                                setParam(.modeledLowCut, Float(idx))
                            }

                            patternRow(
                                selection: modeledPattern,
                                mask: audioUnit.kernelAdapter.allowedPatternsMask(forModeledMic: modeledMic)
                            ) { idx in
                                modeledPattern = idx
                                setParam(.modeledPattern, Float(idx))
                            }
                        }
                    }

                    StudioRotaryKnob(
                        title: "PROXIMITY",
                        value: makeBinding(.modeledProximity, $modeledProximity),
                        range: 1...36, defaultValue: 4.0, unit: "in",
                        accentColor: .orange
                    )
                }
                .padding(10)
                .background(Color.white.opacity(0.04))
                .cornerRadius(8)
                .frame(maxWidth: .infinity)
            }

            // Bottom strip
            HStack(spacing: 18) {
                StudioChannelFader(
                    title: "INPUT", topLabel: "+18", bottomLabel: "-18",
                    value: makeBinding(.inputGain, $inputGain),
                    range: -18...18, defaultValue: 0, peakLevel: inPeak
                )

                VStack(spacing: 8) {
                    Button("PRESERVE BASS") {
                        preserveBass.toggle()
                        setParam(.preserveBass, preserveBass ? 1 : 0)
                    }
                    .buttonStyle(RackPillButton(active: preserveBass, tint: .cyan))

                    Button("PRESERVE TREBLE") {
                        preserveTreble.toggle()
                        setParam(.preserveTreble, preserveTreble ? 1 : 0)
                    }
                    .buttonStyle(RackPillButton(active: preserveTreble, tint: .cyan))
                }

                StudioRotaryKnob(
                    title: "TUBE SATURATION",
                    value: makeBinding(.tubeDrive, $tubeDrive),
                    range: 0...100, defaultValue: 25, unit: "%",
                    accentColor: .orange, size: 60
                )

                VStack(spacing: 8) {
                    Button("AUTO-GAIN") {
                        autoGain.toggle()
                        setParam(.autoGain, autoGain ? 1 : 0)
                    }
                    .buttonStyle(RackPillButton(active: autoGain, tint: .green))

                    Button("A/B BYPASS") {
                        bypass.toggle()
                        setParam(.bypass, bypass ? 1 : 0)
                    }
                    .buttonStyle(RackPillButton(active: bypass, tint: .red))
                }

                StudioChannelFader(
                    title: "OUTPUT", topLabel: "0.0", bottomLabel: "-24",
                    value: makeBinding(.outputGain, $outputGain),
                    range: -24...0, defaultValue: 0, peakLevel: outPeak
                )
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.04))
            .cornerRadius(8)
        }
        .padding(10)
    }

    private func segmentedRow(title: String, labels: [String], selection: Int, onTap: @escaping (Int) -> Void) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.system(size: 9, weight: .semibold)).foregroundColor(.white.opacity(0.6))
            HStack(spacing: 3) {
                ForEach(0..<5) { idx in
                    if idx < labels.count {
                        Button(labels[idx]) { onTap(idx) }
                            .buttonStyle(RackPillButton(active: selection == idx))
                    }
                }
            }
        }
    }

    private func patternRow(selection: Int, mask: Int, onTap: @escaping (Int) -> Void) -> some View {
        let names = ["Omni", "Card", "Super", "Fig-8"]
        return VStack(spacing: 3) {
            Text("Polar Pattern").font(.system(size: 9, weight: .semibold)).foregroundColor(.white.opacity(0.6))
            HStack(spacing: 3) {
                ForEach(0..<4) { idx in
                    let enabled = ((mask >> idx) & 1) == 1
                    Button(names[idx]) { if enabled { onTap(idx) } }
                        .buttonStyle(RackPillButton(active: selection == idx))
                        .opacity(enabled ? 1.0 : 0.28)
                        .disabled(!enabled)
                }
            }
        }
    }

    private func micSelectorOverlay(title: String, names: [String], selectedIndex: Int, onSelect: @escaping (Int) -> Void, onClose: @escaping () -> Void) -> some View {
        ZStack {
            Color.black.opacity(0.65).ignoresSafeArea().onTapGesture(perform: onClose)
            VStack(spacing: 8) {
                HStack {
                    Text(title).font(.system(size: 12, weight: .bold)).foregroundColor(.white)
                    Spacer()
                    Button("Close", action: onClose).foregroundColor(.orange)
                }
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(0..<25) { idx in
                            if idx < names.count {
                                micRowButton(name: names[idx], isSelected: idx == selectedIndex) {
                                    onSelect(idx)
                                }
                            }
                        }
                    }
                }
            }
            .padding(14)
            .frame(width: 320, height: 280)
            .background(Color(red: 0.14, green: 0.15, blue: 0.18))
            .cornerRadius(10)
            .shadow(radius: 20)
        }
    }

    private func micRowButton(name: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(name).foregroundColor(.white)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark").foregroundColor(.orange)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(isSelected ? Color.orange.opacity(0.22) : Color.white.opacity(0.05))
            .cornerRadius(5)
        }
        .hoverEffect(.highlight)
    }

    private func stepSourceMic(_ delta: Int) {
        let count = audioUnit.kernelAdapter.sourceMicNames().count
        guard count > 0 else { return }
        sourceMic = (sourceMic + delta + count) % count
        setParam(.sourceMic, Float(sourceMic))
    }

    private func stepModeledMic(_ delta: Int) {
        let count = audioUnit.kernelAdapter.modeledMicNames().count
        guard count > 0 else { return }
        modeledMic = (modeledMic + delta + count) % count
        setParam(.modeledMic, Float(modeledMic))
    }

    private func makeBinding(_ addr: MicModParamAddress, _ state: FloatBinding) -> FloatBinding {
        Binding(
            get: { state.wrappedValue },
            set: { newVal in
                state.wrappedValue = newVal
                setParam(addr, newVal)
            }
        )
    }

    private func setParam(_ addr: MicModParamAddress, _ val: Float) {
        audioUnit.parameterTree?.parameter(withAddress: addr.rawValue)?.setValue(val, originator: nil)
        curveTick &+= 1
    }

    private func syncFromTree() {
        let k = audioUnit.kernelAdapter
        inputGain = k.valueForParameter(withAddress: MicModParamAddress.inputGain.rawValue)
        sourceMic = Int(k.valueForParameter(withAddress: MicModParamAddress.sourceMic.rawValue))
        sourceLowCut = Int(k.valueForParameter(withAddress: MicModParamAddress.sourceLowCut.rawValue))
        sourcePattern = Int(k.valueForParameter(withAddress: MicModParamAddress.sourcePattern.rawValue))
        sourceProximity = k.valueForParameter(withAddress: MicModParamAddress.sourceProximity.rawValue)
        modeledMic = Int(k.valueForParameter(withAddress: MicModParamAddress.modeledMic.rawValue))
        modeledLowCut = Int(k.valueForParameter(withAddress: MicModParamAddress.modeledLowCut.rawValue))
        modeledPattern = Int(k.valueForParameter(withAddress: MicModParamAddress.modeledPattern.rawValue))
        modeledProximity = k.valueForParameter(withAddress: MicModParamAddress.modeledProximity.rawValue)
        preserveBass = k.valueForParameter(withAddress: MicModParamAddress.preserveBass.rawValue) > 0.5
        preserveTreble = k.valueForParameter(withAddress: MicModParamAddress.preserveTreble.rawValue) > 0.5
        tubeDrive = k.valueForParameter(withAddress: MicModParamAddress.tubeDrive.rawValue)
        outputGain = k.valueForParameter(withAddress: MicModParamAddress.outputGain.rawValue)
        autoGain = k.valueForParameter(withAddress: MicModParamAddress.autoGain.rawValue) > 0.5
        bypass = k.valueForParameter(withAddress: MicModParamAddress.bypass.rawValue) > 0.5
        curveTick &+= 1
    }
}

struct RackPillButton: ButtonStyle {
    var active: Bool
    var tint: Color = .orange

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(active ? .black : .white.opacity(0.85))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(active ? tint : Color.white.opacity(0.08))
            .cornerRadius(4)
            .hoverEffect(.highlight)
    }
}

struct RackDropdownButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(.white)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.55))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.2), lineWidth: 1))
            .cornerRadius(4)
            .hoverEffect(.highlight)
    }
}
