import SwiftUI
import UIKit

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
                Circle()
                    .trim(from: 0.125, to: 0.875)
                    .stroke(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(90))

                Circle()
                    .trim(from: 0.125, to: 0.125 + 0.75 * normalized)
                    .stroke(accentColor, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(90))

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color(white: 0.34), Color(white: 0.14)],
                            center: .topLeading, startRadius: 2, endRadius: size * 0.6
                        )
                    )
                    .padding(6)
                    .shadow(color: .black.opacity(0.6), radius: 3, y: 2)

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

                PeakMeterBar(level: peakLevel)
                    .frame(width: 7, height: 82)
            }

            Text(String(format: "%+.1f dB", value))
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundColor(.white.opacity(0.9))

            Text(title)
                .font(.system(size: 10, weight: .bold, design:.rounded)).foregroundColor(.white.opacity(0.75))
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
let grille = CGRect(x: cx - 16, y: 6, width: 32, height: 26)
let body = CGRect(x: cx - 15, y: 31, width: 30, height: size.height - 37)
ctx.fill(Path(roundedRect: body, cornerRadius: 4), with: bodyColor)
ctx.fill(Path(roundedRect: grille, cornerRadius: 8), with: grilleColor)
}
}
.frame(width: 48, height: 64)
}
}
struct FrequencyCurveView: View {
let adapter: MicModDSPKernelAdapter
let refreshToken: Int
private let freqs: [Float] = {
var arr: [Float] = []
let steps = 72
for i in 0...steps {
let t = Float(i) / Float(steps)
arr.append(20.0 * pow(1000.0, t))
}
return arr
}()
var body: some View {
let _ = refreshToken
GeometryReader { geo in
let w = geo.size.width
let h = geo.size.height
let midY = h * 0.5
let pxPerDb = h / 24.0
ZStack {
RoundedRectangle(cornerRadius: 6)
.fill(Color(red: 0.07, green: 0.09, blue: 0.12))
.overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.12), lineWidth: 1))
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
curvePath(mode: 0, width: w, midY: midY, pxPerDb: pxPerDb)
.stroke(Color.cyan.opacity(0.65), lineWidth: 1.5)
curvePath(mode: 1, width: w, midY: midY, pxPerDb: pxPerDb)
.stroke(Color.orange.opacity(0.75), lineWidth: 1.5)
curvePath(mode: 2, width: w, midY: midY, pxPerDb: pxPerDb)
.stroke(Color.white, lineWidth: 2.2)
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
let freqLabels = ["20", "50", "100", "250", "500", "1k", "2k", "5k", "10k", "20k"]
ForEach(0..<10) { i in
Text(freqLabels[i])
.font(.system(size: 8.5, design: .monospaced))
.foregroundColor(.white.opacity(0.5))
if i < 9 { Spacer() }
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
}
