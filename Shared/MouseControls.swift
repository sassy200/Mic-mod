import SwiftUI
import UIKit

// MARK: - iPadOS Mouse Scroll-Wheel & Trackpad Pointer Overlay
struct PointerScrollOverlay: UIViewRepresentable {
    var onScrollDelta: (CGFloat) -> Void
    var onDoubleClick: () -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleScroll(_:)))
        pan.allowedScrollTypesMask = [.continuous, .discrete]
        pan.minimumNumberOfTouches = 2
        pan.maximumNumberOfTouches = 2
        view.addGestureRecognizer(pan)

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap))
        doubleTap.numberOfTapsRequired = 2
        view.addGestureRecognizer(doubleTap)

        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onScrollDelta = onScrollDelta
        context.coordinator.onDoubleClick = onDoubleClick
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onScrollDelta: onScrollDelta, onDoubleClick: onDoubleClick)
    }

    final class Coordinator: NSObject {
        var onScrollDelta: (CGFloat) -> Void
        var onDoubleClick: () -> Void
        private var lastTranslation: CGFloat = 0

        init(onScrollDelta: @escaping (CGFloat) -> Void, onDoubleClick: @escaping () -> Void) {
            self.onScrollDelta = onScrollDelta
            self.onDoubleClick = onDoubleClick
        }

        @objc func handleScroll(_ gesture: UIPanGestureRecognizer) {
            if gesture.state == .began {
                lastTranslation = 0
            }
            let current = gesture.translation(in: gesture.view).y
            let delta = current - lastTranslation
            lastTranslation = current
            onScrollDelta(-delta)
        }

        @objc func handleDoubleTap() {
            onDoubleClick()
        }
    }
}

// MARK: - Studio Rotary Knob (Mouse Drag + Scroll-Wheel + Click-to-Type)
struct StudioRotaryKnob: View {
    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    let defaultValue: Float
    let unit: String
    var accentColor: Color = Color(red: 0.96, green: 0.65, blue: 0.22)
    var size: CGFloat = 54

    @State private var dragStartValue: Float?
    @State private var isEditingText = false
    @State private var textInput = ""

    private var normalized: Double {
        let span = Double(range.upperBound - range.lowerBound)
        guard span > 0 else { return 0 }
        return Double(value - range.lowerBound) / span
    }

    var body: some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundColor(.white.opacity(0.75))
                .tracking(0.8)

            ZStack {
                // Outer track ring
                Circle()
                    .trim(from: 0.125, to: 0.875)
                    .stroke(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(90))

                // Active value arc
                Circle()
                    .trim(from: 0.125, to: 0.125 + 0.75 * normalized)
                    .stroke(accentColor, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(90))

                // Brushed metal cap
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color(white: 0.34), Color(white: 0.14)],
                            center: .topLeading, startRadius: 2, endRadius: size * 0.6
                        )
                    )
                    .padding(6)
                    .shadow(color: .black.opacity(0.6), radius: 3, y: 2)

                // Pointer notch
                Rectangle()
                    .fill(accentColor)
                    .frame(width: 2.5, height: size * 0.24)
                    .offset(y: -size * 0.22)
                    .rotationEffect(.degrees(-135 + normalized * 270))

                PointerScrollOverlay(
                    onScrollDelta: { delta in
                        let step = (range.upperBound - range.lowerBound) / 140.0
                        let next = value + Float(delta) * step
                        value = min(range.upperBound, max(range.lowerBound, next))
                    },
                    onDoubleClick: {
                        value = defaultValue
                    }
                )
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
            .hoverEffect(.highlight)
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { gesture in
                        if dragStartValue == nil { dragStartValue = value }
                        let span = range.upperBound - range.lowerBound
                        let delta = Float(-gesture.translation.height / 140.0) * span
                        let next = (dragStartValue ?? value) + delta
                        value = min(range.upperBound, max(range.lowerBound, next))
                    }
                    .onEnded { _ in
                        dragStartValue = nil
                    }
            )

            if isEditingText {
                TextField("", text: $textInput, onCommit: {
                    if let parsed = Float(textInput) {
                        value = min(range.upperBound, max(range.lowerBound, parsed))
                    }
                    isEditingText = false
                })
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .multilineTextAlignment(.center)
                .frame(width: 58, height: 18)
                .background(Color.black.opacity(0.8))
                .foregroundColor(.white)
                .cornerRadius(3)
            } else {
                Text(formattedValue)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.9))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.45))
                    .cornerRadius(3)
                    .onTapGesture {
                        textInput = String(format: "%.1f", value)
                        isEditingText = true
                    }
            }
        }
    }

    private var formattedValue: String {
        if unit == "in" && value >= 35.5 { return "Far" }
        if unit == "%" { return String(format: "%.0f%%", value) }
        return String(format: "%.1f %@", value, unit)
    }
}

// MARK: - Vertical Channel Fader + LED Peak Meter
struct StudioChannelFader: View {
    let title: String
    let topLabel: String
    let bottomLabel: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    let defaultValue: Float
    let peakLevel: Float

    @State private var dragStartValue: Float?

    private var normalized: CGFloat {
        let span = CGFloat(range.upperBound - range.lowerBound)
        guard span > 0 else { return 0 }
        return CGFloat(value - range.lowerBound) / span
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                VStack(alignment: .trailing) {
                    Text(topLabel)
                    Spacer()
                    Text(bottomLabel)
                }
                .font(.system(size: 8.5, design: .monospaced))
                .foregroundColor(.white.opacity(0.55))
                .frame(height: 82)

                // Fader track + cap
                GeometryReader { geo in
                    let h = geo.size.height
                    let capY = (1.0 - normalized) * (h - 16)

                    ZStack(alignment: .top) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.black.opacity(0.75))
                            .frame(width: 6)
                            .frame(maxWidth: .infinity)

                        RoundedRectangle(cornerRadius: 3)
                            .fill(LinearGradient(colors: [Color(white: 0.72), Color(white: 0.35)], startPoint: .top, endPoint: .bottom))
                            .frame(width: 22, height: 14)
                            .overlay(Rectangle().fill(Color.black).frame(height: 1.5))
                            .offset(y: capY)

                        PointerScrollOverlay(
                            onScrollDelta: { delta in
                                let step = (range.upperBound - range.lowerBound) / 100.0
                                value = min(range.upperBound, max(range.lowerBound, value + Float(delta) * step))
                            },
                            onDoubleClick: { value = defaultValue }
                        )
                    }
                    .contentShape(Rectangle())
                    .hoverEffect(.highlight)
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { g in
                                if dragStartValue == nil { dragStartValue = value }
                                let span = range.upperBound - range.lowerBound
                                let delta = Float(-g.translation.height / max(1, h - 16)) * span
                                value = min(range.upperBound, max(range.lowerBound, (dragStartValue ?? value) + delta))
                            }
                            .onEnded { _ in dragStartValue = nil }
                    )
                }
                .frame(width: 24, height: 82)

                // Segmented Peak Meter
                PeakMeterBar(level: .frame(width: 7, height: 82)
}
Text(String(format: "%+.1f dB", value))
.font(.system(size: 9.5, weight: .semibold, design: .monospaced))
.foregroundColor(.white.opacity(0.9))
Text(title)
.font(.system(size: 10, weight: .bold, design: .rounded))
.foregroundColor(.white.opacity(0.75))
}
}
}
struct PeakMeterBar: View {
let level: Float
var body: some View {
GeometryReader { geo in
let db = 20.0 * log10(max(1e-5, level))
let norm = CGFloat(min(1.0, max(0.0, (db + 48.0) / 48.0)))
ZStack(alignment: .bottom) {
RoundedRectangle(cornerRadius: 2)
.fill(Color.black.opacity(0.8))
RoundedRectangle(cornerRadius: 2)
.fill(
LinearGradient(
colors: [.green, .green, .yellow, .red],
startPoint: .bottom, endPoint: .top
)
)
.frame(height: geo.size.height * norm)
}
}
}
}
// MARK: - Lightweight Vector Mic Silhouette (< 1KB RAM)
struct VectorMicGraphic: View {
let category: String
var body: some View {
Canvas { ctx, size in
let cx = size.width * 0.5
let bodyColor = GraphicsContext.Shading.linearGradient(
Gradient(colors: [Color(white: 0.65), Color(white: 0.28)]),
startPoint: CGPoint(x: cx - 18, y: 0),
endPoint: CGPoint(x: cx + 18, y: 0)
)
let grilleColor = GraphicsContext.Shading.linearGradient(
Gradient(colors: [Color(white: 0.82), Color(white: 0.42)]),
startPoint: CGPoint(x: cx - 18, y: 0),
endPoint: CGPoint(x: cx + 18, y: 0)
)
if category.contains("Ribbon") {
let rect = CGRect(x: cx - 16, y: 8, width: 32, height: size.height - 16)
ctx.fill(Path(roundedRect: rect, cornerRadius: 14), with: grilleColor)
ctx.stroke(Path(roundedRect: rect, cornerRadius: 14), with: .color(.black.opacity(0.5)), lineWidth: 1.5)
} else if category.contains("Dynamic") {
let head = CGRect(x: cx - 15, y: 6, width: 30, height: 24)
let shaft = CGRect(x: cx - 11, y: 28, width: 22, height: size.height - 34)
ctx.fill(Path(roundedRect: shaft, cornerRadius: 4), with: bodyColor)
ctx.fill(Path(roundedRect: head, cornerRadius: 10), with: grilleColor)
} else {
// Classic Large-Diaphragm Tube/FET Condenser
let grille = CGRect(x: cx - 16, y: 6, width: 32, height: 26)
let body = CGRect(x: cx - 15, y: 31, width: 30, height: size.height - 37)
ctx.fill(Path(roundedRect: body, cornerRadius: 4), with: bodyColor)
ctx.fill(Path(roundedRect: grille, cornerRadius: 8), with: grilleColor)
}
}
.frame(width: 48, height: 64)
}
}
// MARK: - Logarithmic Frequency Response Graph
struct FrequencyCurveView: View {
let adapter: MicModDSPKernelAdapter
let refreshToken: Int
private let freqs: [Float] = {
var arr: [Float] = []
let steps = 72
for i in 0...steps {
let t = Float(i) / Float(steps)
arr.append(20.0 * pow(1000.0, t)) // 20 Hz -> 20,000 Hz
}
return arr
}()
var body: some View {
let _ = refreshToken
GeometryReader { geo in
let w = geo.size.width
let h = geo.size.height
let midY = h * 0.5
let pxPerDb = h / 24.0 // +/- 12 dB range
ZStack {
RoundedRectangle(cornerRadius: 6)
.fill(Color(red: 0.07, green: 0.09, blue: 0.12))
.overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.12), lineWidth: 1))
// Grid lines
Path { path in
path.move(to: CGPoint(x: 0, y: midY))
path.addLine(to: CGPoint(x: w, y: midY))
for d in [-6.0, 6.0] {
let y = midY - CGFloat(d) * pxPerDb
path.move(to: CGPoint(x: 0, y: y))
path.addLine(to: CGPoint(x: w, y: y))
}
}
.stroke(Color.white.opacity(0.08), lineWidth: 1)
// Source Inverse Curve (Teal)
curvePath(mode: 0, width: w, midY: midY, pxPerDb: pxPerDb)
.stroke(Color.cyan.opacity(0.65), lineWidth: 1.5)
// Modeled Target Curve (Amber)
curvePath(mode: 1, width: w, midY: midY, pxPerDb: pxPerDb)
.stroke(Color.orange.opacity(0.75), lineWidth: 1.5)
// Net Combined Curve (Bright White)
curvePath(mode: 2, width: w, midY: midY, pxPerDb: pxPerDb)
.stroke(Color.white, lineWidth: 2.2)
// Axis Labels
VStack {
HStack {
Text("+12 dB")
Spacer()
Text("SRC / MODEL / NET EQ")
Spacer()
Text("FREQUENCY")
}
.font(.system(size: 8.5, weight: .semibold, design: .monospaced))
.foregroundColor(.white.opacity(0.45))
Spacer()
HStack {
ForEach(["20", "50", "100", "250", "500", "1k", "2k", "5k", "10k", "20k"], id: .self) { label in
Text(label)
.font(.system(size: 8.5, design: .monospaced))
.foregroundColor(.white.opacity(0.5))
if label != "20k" { Spacer() }
}
}
}
.padding(6)
}
}
}
private func curvePath(mode: Int, width: CGFloat, midY: CGFloat, pxPerDb: CGFloat) -> Path {
Path { path in
for (idx, f) in freqs.enumerated() {
let x = width * (CGFloat(idx) / CGFloat(max(1, freqs.count - 1)))
let db = adapter.evaluateCurveDb(atFrequency: f, mode: mode)
let y = midY - CGFloat(db) * pxPerDb
if idx == 0 {
path.move(to: CGPoint(x: x, y: y))
} else {
path.addLine(to: CGPoint(x: x, y: y))
}
}
}
}
}---

### 10. `MicModAU/AudioUnitViewController.swift`
Adaptive Logic Pro for iPad UI controller (`AUAudioUnitFactory`) that renders the compact strip in **Plug-in Tile** mode and the full 3-column Antares console in **Details View** without overlapping Logic's native top bar:

```swift
import CoreAudioKit
import SwiftUI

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

// MARK: - Main Studio Console View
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

    // Logic Pro Compact Tile View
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

            StudioRotaryKnob(title: "PROXIMITY", value: binding(.modeledProximity, $modeledProximity), range: 1...36, defaultValue: 4, unit: "in", size: 42)
            StudioRotaryKnob(title: "TUBE", value: binding(.tubeDrive, $tubeDrive), range: 0...100, defaultValue: 25, unit: "%", size: 42)
            PeakMeterBar(level: outPeak).frame(width: 10, height: 54)
        }
        .padding(.horizontal, 12)
    }

    // Full Details Console View
    private var fullDetailsView: some View {
        let srcNames = audioUnit.kernelAdapter.sourceMicNames()
        let modNames = audioUnit.kernelAdapter.modeledMicNames()
        let modCats = audioUnit.kernelAdapter.modeledMicCategories()

        return VStack(spacing: 8) {
            HStack(spacing: 10) {
                // LEFT: Source Mic Rack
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
                        sourceLowCut = idx; setParam(.sourceLowCut, Float(idx))
                    }

                    patternRow(
                        selection: sourcePattern,
                        mask: audioUnit.kernelAdapter.allowedPatternsMask(forSourceMic: sourceMic)
                    ) { idx in
                        sourcePattern = idx; setParam(.sourcePattern, Float(idx))
                    }

                    StudioRotaryKnob(
                        title: "PROXIMITY",
                        value: binding(.sourceProximity, $sourceProximity),
                        range: 1...36, defaultValue: 6.0, unit: "in",
                        accentColor: .cyan
                    )
                }
                .padding(10)
                .background(Color.white.opacity(0.04))
                .cornerRadius(8)
                .frame(maxWidth: .infinity)

                // CENTER: Live EQ Curve + Quick Source Calibration Pill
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

                // RIGHT: Modeled Mic Rack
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
modeledLowCut = idx; setParam(.modeledLowCut, Float(idx))
}
patternRow(
selection: modeledPattern,
mask: audioUnit.kernelAdapter.allowedPatternsMask(forModeledMic: modeledMic)
) { idx in
modeledPattern = idx; setParam(.modeledPattern, Float(idx))
}
}
}
StudioRotaryKnob(
title: "PROXIMITY",
value: binding(.modeledProximity, $modeledProximity),
range: 1...36, defaultValue: 4.0, unit: "in",
accentColor: .orange
)
}
.padding(10)
.background(Color.white.opacity(0.04))
.cornerRadius(8)
.frame(maxWidth: .infinity)
}
// BOTTOM: Master Strip (Input Fader, Preserve Bass/Treble, Tube Saturation, Output Attenuator)
HStack(spacing: 18) {
StudioChannelFader(
title: "INPUT", topLabel: "+18", bottomLabel: "-18",
value: binding(.inputGain, $inputGain),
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
value: binding(.tubeDrive, $tubeDrive),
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
value: binding(.outputGain, $outputGain),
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
ForEach(labels.indices, id: .self) { idx in
Button(labels[idx]) { onTap(idx) }
.buttonStyle(RackPillButton(active: selection == idx))
}
}
}
}
private func patternRow(selection: Int, mask: Int, onTap: @escaping (Int) -> Void) -> some View {
let names = ["Omni", "Card", "Super", "Fig-8"]
return VStack(spacing: 3) {
Text("Polar Pattern").font(.system(size: 9, weight: .semibold)).foregroundColor(.white.opacity(0.6))
HStack(spacing: 3) {
ForEach(0..<4, id: .self) { idx in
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
ForEach(names.indices, id: .self) { idx in
Button {
onSelect(idx)
} label: {
HStack {
Text(names[idx]).foregroundColor(.white)
Spacer()
if idx == selectedIndex {
Image(systemName: "checkmark").foregroundColor(.orange)
}
}
.padding(.horizontal, 10)
.padding(.vertical, 6)
.background(idx == selectedIndex ? Color.orange.opacity(0.22) : Color.white.opacity(0.05))
.cornerRadius(5)
}
.hoverEffect(.highlight)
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
private func binding(_ addr: MicModParamAddress, _ state: Binding) -> Binding {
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

---

### 11. `MicModApp/MicModApp.swift`
Standalone iPad host container app—launching it once after sideloading registers the AUv3 for **Logic Pro for iPad**, and includes a headphone-safe **Live Mic Monitor** toggle so you can audition your iPad 9 mic immediately:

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
            componentType: 0x61756678,         // 'aufx'
            componentSubType: 0x6d636d6d,      // 'mcmm'
            componentManufacturer: 0x416e7472, // 'Antr'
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
