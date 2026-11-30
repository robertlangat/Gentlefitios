import UIKit

/// Draws the sample catalog's `gen://style/seed` pictures on the device —
/// original, deterministic illustrations (CC0) so the online-catalog code path
/// works without a server or third-party images.
enum ProceduralImages {
    static func isProcedural(_ url: String) -> Bool { url.hasPrefix("gen://") }

    static func render(_ url: String, size: Int) -> CGImage? {
        let parts = url.dropFirst("gen://".count).split(separator: "/")
        let style = parts.first.map(String.init) ?? "spectrum"
        let seed = parts.count > 1 ? UInt64(parts[1]) ?? 1 : 1
        var rng = SeededRandom(seed: seed)
        let s = CGFloat(size)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: s, height: s), format: format).image { r in
            let c = r.cgContext
            switch style {
            case "bloom": bloom(c, s, &rng)
            case "hills": hills(c, s, &rng)
            case "fishes": fishes(c, s, &rng)
            case "mosaic": mosaic(c, s, &rng)
            case "arches": arches(c, s, &rng)
            case "confetti": confetti(c, s, &rng)
            default: spectrum(c, s, &rng)
            }
        }
        return image.cgImage
    }

    private static func f(_ rng: inout SeededRandom) -> CGFloat { CGFloat(rng.nextFloat()) }

    private static func hsv(_ h: CGFloat, _ s: CGFloat, _ v: CGFloat) -> CGColor {
        var hue = h.truncatingRemainder(dividingBy: 360) / 360
        if hue < 0 { hue += 1 }
        return UIColor(hue: hue, saturation: s, brightness: v, alpha: 1).cgColor
    }

    private static func vertical(_ c: CGContext, _ s: CGFloat, _ top: CGColor, _ bottom: CGColor) {
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [top, bottom] as CFArray, locations: [0, 1]) {
            c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: s), options: [])
        }
    }

    private static func bloom(_ c: CGContext, _ s: CGFloat, _ r: inout SeededRandom) {
        let hue = f(&r) * 360
        vertical(c, s, hsv(hue + 90, 0.25, 0.92), hsv(hue + 120, 0.45, 0.55))
        for _ in 0..<26 {
            let cx = f(&r) * s, cy = f(&r) * s, rad = s * (0.04 + f(&r) * 0.09)
            let petals = [5, 6, 8][Int(r.next() % 3)]
            c.setFillColor(hsv(hue + f(&r) * 80 - 40, 0.55 + f(&r) * 0.3, 0.95))
            let rot = f(&r) * 6
            for k in 0..<petals {
                c.saveGState()
                c.translateBy(x: cx, y: cy)
                c.rotate(by: rot + 2 * .pi * CGFloat(k) / CGFloat(petals))
                c.fillEllipse(in: CGRect(x: 0, y: -rad * 0.28, width: rad, height: rad * 0.56))
                c.restoreGState()
            }
            c.setFillColor(hsv(45, 0.8, 0.95))
            c.fillEllipse(in: CGRect(x: cx - rad * 0.25, y: cy - rad * 0.25, width: rad * 0.5, height: rad * 0.5))
        }
    }

    private static func hills(_ c: CGContext, _ s: CGFloat, _ r: inout SeededRandom) {
        let hue = f(&r) * 360
        vertical(c, s, hsv(hue, 0.35, 0.98), hsv(hue + 30, 0.15, 1))
        c.setFillColor(hsv(hue + 40, 0.2, 1))
        let sx = s * (0.2 + f(&r) * 0.6)
        c.fillEllipse(in: CGRect(x: sx - s * 0.08, y: s * 0.17, width: s * 0.16, height: s * 0.16))
        for layer in 0..<5 {
            let base = s * (0.4 + CGFloat(layer) * 0.12)
            c.beginPath()
            c.move(to: CGPoint(x: 0, y: s))
            var x: CGFloat = 0
            while x <= s + 40 {
                c.addLine(to: CGPoint(x: x, y: base - f(&r) * s * 0.1))
                x += s * (0.04 + f(&r) * 0.06)
            }
            c.addLine(to: CGPoint(x: s, y: s))
            c.closePath()
            c.setFillColor(hsv(hue + 180 + CGFloat(layer) * 8, 0.3 + CGFloat(layer) * 0.08, 0.8 - CGFloat(layer) * 0.13))
            c.fillPath()
        }
    }

    private static func fishes(_ c: CGContext, _ s: CGFloat, _ r: inout SeededRandom) {
        vertical(c, s, UIColor(red: 0.24, green: 0.5, blue: 0.58, alpha: 1).cgColor, UIColor(red: 0.06, green: 0.18, blue: 0.28, alpha: 1).cgColor)
        let colors: [UIColor] = [UIColor(red: 0.96, green: 0.5, blue: 0.2, alpha: 1), .white,
                                 UIColor(red: 0.9, green: 0.27, blue: 0.2, alpha: 1), UIColor(red: 0.98, green: 0.78, blue: 0.24, alpha: 1)]
        for _ in 0..<18 {
            let x = f(&r) * s, y = f(&r) * s, len = s * (0.08 + f(&r) * 0.1)
            c.saveGState()
            c.translateBy(x: x, y: y)
            c.rotate(by: f(&r) * 2 * .pi)
            c.setFillColor(colors[Int(r.next() % 4)].cgColor)
            c.fillEllipse(in: CGRect(x: -len / 2, y: -len * 0.18, width: len, height: len * 0.36))
            c.beginPath()
            c.move(to: CGPoint(x: -len * 0.45, y: 0))
            c.addLine(to: CGPoint(x: -len * 0.8, y: -len * 0.2))
            c.addLine(to: CGPoint(x: -len * 0.8, y: len * 0.2))
            c.closePath()
            c.fillPath()
            c.setFillColor(UIColor.black.cgColor)
            c.fillEllipse(in: CGRect(x: len * 0.27, y: -len * 0.07, width: len * 0.06, height: len * 0.06))
            c.restoreGState()
        }
    }

    private static func mosaic(_ c: CGContext, _ s: CGFloat, _ r: inout SeededRandom) {
        let hue = f(&r) * 360
        c.setFillColor(UIColor(red: 0.96, green: 0.93, blue: 0.89, alpha: 1).cgColor)
        c.fill(CGRect(x: 0, y: 0, width: s, height: s))
        let n = 10 + Int(r.next() % 8), t = s / CGFloat(n)
        let cx = s * f(&r), cy = s * f(&r)
        for gy in 0..<n {
            for gx in 0..<n {
                let x = CGFloat(gx) * t, y = CGFloat(gy) * t
                let ring = Int(hypot(x - cx, y - cy) / (t * 1.4))
                c.setFillColor(hsv(hue + CGFloat(ring) * 37, 0.55, 0.85))
                let m = t * 0.08
                let rect = CGRect(x: x + m, y: y + m, width: t - 2 * m, height: t - 2 * m)
                if (gx + gy + ring) % 3 == 0 { c.fillEllipse(in: rect) } else { c.fill(rect) }
            }
        }
    }

    private static func arches(_ c: CGContext, _ s: CGFloat, _ r: inout SeededRandom) {
        let hue = f(&r) * 360
        vertical(c, s, hsv(hue, 0.3, 0.98), hsv(hue + 40, 0.2, 0.85))
        let count = 3 + Int(r.next() % 3), span = s / CGFloat(count), top = s * (0.3 + f(&r) * 0.15)
        c.setFillColor(hsv(30, 0.25, 0.7))
        c.fill(CGRect(x: 0, y: top, width: s, height: s * 0.72 - top))
        c.setFillColor(hsv(hue, 0.3, 0.95))
        for k in 0..<count {
            let x0 = CGFloat(k) * span
            c.fillEllipse(in: CGRect(x: x0 + span * 0.15, y: top + s * 0.1, width: span * 0.7, height: s * 0.85 - top))
        }
        c.setFillColor(hsv(205, 0.45, 0.6))
        c.fill(CGRect(x: 0, y: s * 0.72, width: s, height: s * 0.28))
        c.setStrokeColor(hsv(205, 0.2, 0.85))
        c.setLineWidth(s * 0.004)
        for _ in 0..<60 {
            let y = s * 0.74 + f(&r) * s * 0.25, x = f(&r) * s
            c.move(to: CGPoint(x: x, y: y))
            c.addLine(to: CGPoint(x: x + s * 0.05 + f(&r) * s * 0.08, y: y))
        }
        c.strokePath()
    }

    private static func spectrum(_ c: CGContext, _ s: CGFloat, _ r: inout SeededRandom) {
        let hue = f(&r) * 360
        let bands = 40, w = s / CGFloat(bands)
        for i in 0..<bands {
            c.saveGState()
            c.clip(to: CGRect(x: CGFloat(i) * w, y: 0, width: w + 1, height: s))
            vertical(c, s, hsv(hue + CGFloat(i) * 9, 0.75, 1), hsv(hue + CGFloat(i) * 9 + 60, 0.6, 0.75))
            c.restoreGState()
        }
        c.setFillColor(UIColor(white: 1, alpha: 0.24).cgColor)
        for _ in 0..<12 {
            let rad = s * (0.03 + f(&r) * 0.12), x = f(&r) * s, y = f(&r) * s
            c.fillEllipse(in: CGRect(x: x - rad, y: y - rad, width: rad * 2, height: rad * 2))
        }
    }

    private static func confetti(_ c: CGContext, _ s: CGFloat, _ r: inout SeededRandom) {
        c.setFillColor(UIColor(red: 0.98, green: 0.96, blue: 0.93, alpha: 1).cgColor)
        c.fill(CGRect(x: 0, y: 0, width: s, height: s))
        let hue = f(&r) * 360
        for _ in 0..<1400 {
            let x = f(&r) * s, y = f(&r) * s, d = s * (0.006 + f(&r) * 0.014)
            let col = hsv(hue + CGFloat(r.next() % 6) * 60, 0.6, 0.9)
            if r.nextBool() {
                c.setFillColor(col)
                c.fillEllipse(in: CGRect(x: x - d, y: y - d, width: d * 2, height: d * 2))
            } else {
                let a = f(&r) * .pi
                c.setStrokeColor(col)
                c.setLineWidth(d)
                c.move(to: CGPoint(x: x, y: y))
                c.addLine(to: CGPoint(x: x + cos(a) * d * 2.5, y: y + sin(a) * d * 2.5))
                c.strokePath()
            }
        }
    }
}
