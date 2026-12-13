import SwiftUI

/// The crop as the engine reports it (`lc_editor_crop`). `rect` and `frame` are [x0, y0, x1, y1] in
/// the straightened frame; `frame` is the area the crop tool's image shows.
struct CropState: Decodable, Equatable, Sendable {
    let rect: [Double]
    let frame: [Double]
    let angle: Double
    /// Locked aspect (w, h), or nil when free.
    let aspect: [Double]?
}

/// The crop box over the crop tool's (uncropped) image: drag a corner to resize, drag inside to
/// move. With a locked aspect, corners keep it. `onCommit` gets the new rect in the straightened
/// frame when a drag ends.
struct CropOverlay: View {
    /// Pixel size of the image shown (to place the box and to keep a locked aspect).
    let imageSize: CGSize
    let state: CropState
    let onCommit: ([Double]) -> Void

    /// The box while a drag is under way, in 0...1 of the image; nil = as `state` says.
    @State private var dragging: CGRect?
    @State private var start: CGRect?

    private static let minSide = 0.05

    var body: some View {
        GeometryReader { geo in
            let img = fitted(in: geo.size)
            let box = dragging ?? stateBox
            let r = CGRect(x: img.minX + box.minX * img.width, y: img.minY + box.minY * img.height,
                           width: box.width * img.width, height: box.height * img.height)
            ZStack(alignment: .topLeading) {
                // dim what the crop leaves out
                Path { p in
                    p.addRect(img)
                    p.addRect(r)
                }
                .fill(Color.black.opacity(0.5), style: FillStyle(eoFill: true))
                // thirds and border
                Path { p in
                    for i in 1..<3 {
                        let f = CGFloat(i) / 3
                        p.move(to: CGPoint(x: r.minX + r.width * f, y: r.minY)); p.addLine(to: CGPoint(x: r.minX + r.width * f, y: r.maxY))
                        p.move(to: CGPoint(x: r.minX, y: r.minY + r.height * f)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * f))
                    }
                }
                .stroke(Color.white.opacity(0.5), lineWidth: 0.5)
                Rectangle().path(in: r).stroke(Color.white, lineWidth: 1.5)
                // drag inside to move
                Color.clear
                    .contentShape(Rectangle())
                    .frame(width: max(r.width - 44, 1), height: max(r.height - 44, 1))
                    .gesture(moveDrag(img))
                    .position(x: r.midX, y: r.midY)
                // corners: 0 top-left, 1 top-right, 2 bottom-left, 3 bottom-right
                ForEach(0..<4, id: \.self) { c in
                    CornerMark(corner: c)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                        .gesture(cornerDrag(c, img))
                        .position(x: c % 2 == 0 ? r.minX : r.maxX, y: c < 2 ? r.minY : r.maxY)
                }
            }
        }
    }

    /// The image's rect when scaled to fit `size`, centred (as `scaledToFit` draws it).
    private func fitted(in size: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return CGRect(origin: .zero, size: size) }
        let s = min(size.width / imageSize.width, size.height / imageSize.height)
        let w = imageSize.width * s, h = imageSize.height * s
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }

    /// The crop from `state`, in 0...1 of the image.
    private var stateBox: CGRect {
        let f = state.frame, r = state.rect
        guard f.count == 4, r.count == 4, f[2] > f[0], f[3] > f[1] else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        let fw = f[2] - f[0], fh = f[3] - f[1]
        return CGRect(x: (r[0] - f[0]) / fw, y: (r[1] - f[1]) / fh, width: (r[2] - r[0]) / fw, height: (r[3] - r[1]) / fh)
    }

    /// Width / height of a locked aspect in 0...1 units of the image, or nil when free.
    private var lockedRatio: CGFloat? {
        guard let a = state.aspect, a.count == 2, a[0] > 0, a[1] > 0, imageSize.width > 0 else { return nil }
        return CGFloat(a[0] / a[1]) * imageSize.height / imageSize.width
    }

    private func moveDrag(_ img: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { g in
                let b = start ?? stateBox
                if start == nil { start = b }
                var n = b.offsetBy(dx: g.translation.width / img.width, dy: g.translation.height / img.height)
                n.origin.x = min(max(n.minX, 0), 1 - n.width)
                n.origin.y = min(max(n.minY, 0), 1 - n.height)
                dragging = n
            }
            .onEnded { _ in commit() }
    }

    private func cornerDrag(_ c: Int, _ img: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { g in
                let b = start ?? stateBox
                if start == nil { start = b }
                // the fixed corner is the opposite one
                let fx = c % 2 == 0 ? b.maxX : b.minX, fy = c < 2 ? b.maxY : b.minY
                var x = (c % 2 == 0 ? b.minX : b.maxX) + g.translation.width / img.width
                var y = (c < 2 ? b.minY : b.maxY) + g.translation.height / img.height
                x = min(max(x, 0), 1); y = min(max(y, 0), 1)
                var w = max(abs(x - fx), Self.minSide), h = max(abs(y - fy), Self.minSide)
                if let ratio = lockedRatio {
                    // keep the aspect: follow the larger move, then fit inside the image
                    if w / ratio > h { h = w / ratio } else { w = h * ratio }
                    let roomX = c % 2 == 0 ? fx : 1 - fx, roomY = c < 2 ? fy : 1 - fy
                    let k = min(1, roomX / w, roomY / h)
                    w *= k; h *= k
                }
                dragging = CGRect(x: c % 2 == 0 ? fx - w : fx, y: c < 2 ? fy - h : fy, width: w, height: h)
            }
            .onEnded { _ in commit() }
    }

    private func commit() {
        defer { start = nil }
        guard let b = dragging else { return }
        let f = state.frame
        guard f.count == 4 else { dragging = nil; return }
        let fw = f[2] - f[0], fh = f[3] - f[1]
        onCommit([f[0] + b.minX * fw, f[1] + b.minY * fh, f[0] + b.maxX * fw, f[1] + b.maxY * fh])
        dragging = nil // the engine's crop (state) takes over
    }
}

/// An L-shaped corner handle.
private struct CornerMark: View {
    let corner: Int

    var body: some View {
        Canvas { ctx, size in
            let cx = size.width / 2, cy = size.height / 2, l: CGFloat = 16
            let dx: CGFloat = corner % 2 == 0 ? 1 : -1, dy: CGFloat = corner < 2 ? 1 : -1
            var p = Path()
            p.move(to: CGPoint(x: cx + dx * l, y: cy)); p.addLine(to: CGPoint(x: cx, y: cy)); p.addLine(to: CGPoint(x: cx, y: cy + dy * l))
            ctx.stroke(p, with: .color(.white), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
        }
    }
}
