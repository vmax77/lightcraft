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
