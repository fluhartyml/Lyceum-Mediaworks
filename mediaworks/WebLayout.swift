// REM  Mac only — where each piece of the Network web goes (NetworkWeb.swift), and how wide a name may be (HardwareMap too).
//
//  WebLayout.swift
//  mediaworks
//
// REM  WHOLE NAMES, NO "…" — amber 2026-12-08 line 041. A long name takes as many lines as it needs.
// REM  EVERYTHING MAKES ROOM — his word 2026-11-14: "youre supposed to use contengent sizing so enerything fits naturally".
// REM  Taller labels can run into each other, so every piece is kept inside the edges, and when two would still touch, the
// REM  web is laid out on a bigger sheet and drawn smaller as one piece, the way the Hardware map does it.
//

#if os(macOS)
import AppKit

struct WebLayout {
    static let widestName: CGFloat = 170

    /// Smaller than 1 when the web was laid out on a bigger sheet to make room.
    let scale: CGFloat
    let sheet: CGSize
    let center: CGPoint
    let servers: [CGPoint]
    let devices: [CGPoint]

    /// `me`, `servers` and `devices` are the sizes of their pictures with the words under them.
    init(size: CGSize, me: CGSize, servers ups: [CGSize], devices around: [CGSize]) {
        // The oval widens toward the edges first; only then does the sheet grow.
        let ovals: [(x: CGFloat, y: CGFloat)] = [(0.40, 0.36), (0.45, 0.36), (0.50, 0.40), (0.50, 0.45), (0.60, 0.45), (0.70, 0.45)]
        var room: CGFloat = 1, oval = 0
        while true {
            let sheet = CGSize(width: size.width * room, height: size.height * room)
            let center = CGPoint(x: sheet.width / 2, y: sheet.height * 0.55)
            let top = ups.indices.map { i in
                Self.inside(CGPoint(x: sheet.width * CGFloat(i + 1) / CGFloat(ups.count + 1), y: 42), ups[i], sheet)
            }
            // Devices on an oval around this Mac (screen y points down). Up to 8: the sides and underneath, from just above
            // the right, round the bottom, to just above the left — the top is where the servers sit. More: the whole ring.
            let ring = around.indices.map { i -> CGPoint in
                let n = Double(around.count)
                let a: Double = around.count > 8
                    ? 2 * Double.pi * (Double(i) + 0.5) / n
                    : (-0.15 * Double.pi) + (1.3 * Double.pi) * (n == 1 ? 0.5 : Double(i) / (n - 1))
                return Self.inside(CGPoint(x: center.x + sheet.width * ovals[oval].x * CGFloat(cos(a)),
                                           y: center.y + sheet.height * ovals[oval].y * CGFloat(sin(a))), around[i], sheet)
            }
            let boxes = zip([center] + top + ring, [me] + ups + around).map { at, box in
                CGRect(x: at.x - box.width / 2, y: at.y - box.height / 2, width: box.width, height: box.height).insetBy(dx: -3, dy: -2)
            }
            let touching = boxes.indices.contains { i in boxes[(i + 1)...].contains { $0.intersects(boxes[i]) } }
            if !touching || room >= 3 {
                (scale, self.sheet, self.center, servers, devices) = (1 / room, sheet, center, top, ring)
                return
            }
            oval += 1
            if oval == ovals.count { oval = 0; room += 0.05 }
        }
    }

    private static func inside(_ p: CGPoint, _ box: CGSize, _ sheet: CGSize) -> CGPoint {
        CGPoint(x: max(box.width / 2, min(sheet.width - box.width / 2, p.x)),
                y: max(box.height / 2, min(sheet.height - box.height / 2, p.y)))
    }

    /// The size of `text` at 18 points, on as many lines as it needs.
    static func words(_ text: String, bold: Bool = false, widest: CGFloat = widestName) -> CGSize {
        let r = (text as NSString).boundingRect(with: CGSize(width: widest, height: .greatestFiniteMagnitude),
                                                options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                attributes: [.font: NSFont.systemFont(ofSize: 18, weight: bold ? .bold : .regular)])
        return CGSize(width: min(widest, r.width.rounded(.up) + 2), height: r.height.rounded(.up))
    }

    /// A picture of `symbol` points with a name and its extra lines under it.
    static func box(_ name: String, symbol: CGFloat, bold: Bool = false, detail: [String] = []) -> CGSize {
        let label = words(name, bold: bold), extra = detail.map { words($0, widest: 400) }
        return CGSize(width: max(symbol * 1.35, ([label] + extra).map(\.width).max() ?? 0),
                      height: symbol * 1.2 + 2 + label.height + extra.reduce(0) { $0 + $1.height + 2 })
    }
}
#endif
