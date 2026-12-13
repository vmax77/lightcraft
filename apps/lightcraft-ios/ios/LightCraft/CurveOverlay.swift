import SwiftUI

/// The parametric tone curve, sampled from 0 to 1 (`y`), and its three region splits.
struct CurveShape: Decodable, Equatable, Sendable {
    let y: [Double]
    let splits: [Double]
}

/// The curve drawn on a translucent square: grid, region splits (dashed) and the curve.
struct CurveGraph: View {
    let curve: CurveShape
    var lineWidth: CGFloat = 2

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            var grid = Path()
            for i in 1..<4 {
                let f = CGFloat(i) / 4
                grid.move(to: CGPoint(x: w * f, y: 0)); grid.addLine(to: CGPoint(x: w * f, y: h))
                grid.move(to: CGPoint(x: 0, y: h * f)); grid.addLine(to: CGPoint(x: w, y: h * f))
            }
            ctx.stroke(grid, with: .color(.white.opacity(0.18)), lineWidth: 0.5)
            var splits = Path()
            for s in curve.splits {
                splits.move(to: CGPoint(x: w * s, y: 0)); splits.addLine(to: CGPoint(x: w * s, y: h))
            }
            ctx.stroke(splits, with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
            var diagonal = Path()
            diagonal.move(to: CGPoint(x: 0, y: h)); diagonal.addLine(to: CGPoint(x: w, y: 0))
            ctx.stroke(diagonal, with: .color(.white.opacity(0.15)), lineWidth: 0.75)
            guard curve.y.count > 1 else { return }
            var line = Path()
            for (i, v) in curve.y.enumerated() {
                let p = CGPoint(x: w * CGFloat(i) / CGFloat(curve.y.count - 1), y: h * (1 - min(max(v, 0), 1)))
                if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
            }
            ctx.stroke(line, with: .color(.white), lineWidth: lineWidth)
        }
        .background(.black.opacity(0.35))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityLabel("Tone curve")
    }
}

/// The curve with handles to drag, as on the desktop's parametric curve:
/// - a dot in each of the four regions: drag it up or down to bend that region
///   (Shadows, Darks, Lights, Highlights);
/// - a small tab under each dashed split line: drag it sideways to move the split.
/// Every change goes through `onSet` as a develop control value, so the sliders follow.
struct CurveEditor: View {
    let curve: CurveShape
    /// Current control values by id (for the amounts and splits being dragged).
    let values: [String: Double]
    let onSet: (String, Double) -> Void

    static let amounts = ["curve.shadows", "curve.darks", "curve.lights", "curve.highlights"]
    static let splits = ["curve.splitShadows", "curve.splitMid", "curve.splitHighlights"]
    /// Ranges of the split controls, in percent (as the engine's control specs).
    static let splitRanges: [ClosedRange<Double>] = [10...70, 20...80, 30...90]

    /// The value a drag started from, so the handle follows the finger from where it was grabbed.
    @State private var dragStart: Double?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let bounds = [0.0] + curve.splits + [1.0]
            ZStack(alignment: .topLeading) {
                CurveGraph(curve: curve, lineWidth: 2.5)
                if curve.splits.count == 3 {
                ForEach(0..<4, id: \.self) { i in
                    let x = (bounds[i] + bounds[i + 1]) / 2
                    Circle()
                        .fill(.white)
                        .frame(width: 18, height: 18)
                        .shadow(radius: 2)
                        .frame(width: 44, height: 44) // a finger-sized target
                        .contentShape(Rectangle())
                        // the gesture before `position`, so only the handle (not the whole graph) grabs
                        .gesture(amountDrag(Self.amounts[i], height: h))
                        .position(x: w * x, y: h * (1 - sample(x)))
                }
                ForEach(0..<3, id: \.self) { i in
                    Image(systemName: "arrowtriangle.up.fill")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(width: 44, height: 32)
                        .contentShape(Rectangle())
                        .gesture(splitDrag(i, width: w))
                        .position(x: w * curve.splits[i], y: h - 12)
                }
                }
            }
        }
    }

    /// The curve's value at `x` (0...1), from its samples.
    private func sample(_ x: Double) -> Double {
        guard curve.y.count > 1 else { return x }
        let f = min(max(x, 0), 1) * Double(curve.y.count - 1)
        let i = Int(f), j = min(i + 1, curve.y.count - 1)
        return curve.y[i] + (curve.y[j] - curve.y[i]) * (f - Double(i))
    }

    /// Dragging a full graph height changes the amount by 200 (the whole -100...100 range).
    private func amountDrag(_ id: String, height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { g in
                let start = dragStart ?? values[id] ?? 0
                if dragStart == nil { dragStart = start }
                let v = start - Double(g.translation.height / max(height, 1)) * 200
                onSet(id, min(max(v, -100), 100).rounded())
            }
            .onEnded { _ in dragStart = nil }
    }

    private func splitDrag(_ i: Int, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { g in
                let id = Self.splits[i]
                let start = dragStart ?? values[id] ?? curve.splits[i] * 100
                if dragStart == nil { dragStart = start }
                let v = start + Double(g.translation.width / max(width, 1)) * 100
                let r = Self.splitRanges[i]
                onSet(id, min(max(v, r.lowerBound), r.upperBound).rounded())
            }
            .onEnded { _ in dragStart = nil }
    }
}
