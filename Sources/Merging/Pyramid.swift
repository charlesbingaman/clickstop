import Foundation

/// A picture taken apart into fine, coarse and coarser detail, and what is left. Put together again, no seam shows between parts that come from different photos.
struct Pyramid {
    var levels: [Sheet]

    /// Down to where the short side has only a few pixels.
    static func depth(_ width: Int, _ height: Int) -> Int { max(Int(log2(Double(max(min(width, height), 2)) / 12)), 1) }

    /// Each level holds the detail that the next smaller one does not. The fourth numbers are how much each pixel counts, smoothed from level to level.
    init(_ picture: Sheet, depth: Int) {
        levels = []
        var now = picture
        for _ in 0..<depth {
            let small = now.halved(), rough = small.doubled(now.width, now.height), detail = Sheet(now.width, now.height)
            let (a, b, target, width) = (now.pixels, rough.pixels, detail.pixels, now.width)
            // Colors come weighted, so they are divided by how much they count.
            rows(now.height) { y in
                for i in y * width..<(y + 1) * width {
                    let count = a[i].w
                    var value = count > 1e-6 ? a[i] / count - b[i] / max(b[i].w, 1e-6) : .zero
                    value.w = count
                    target[i] = value
                }
            }
            levels.append(detail)
            now = small
        }
        let rest = Sheet(now.width, now.height), (source, target) = (now.pixels, rest.pixels)
        for i in 0..<now.count {
            let count = source[i].w
            target[i] = source[i] / max(count, 1e-6)
            target[i].w = count
        }
        levels.append(rest)
    }

    /// Puts the levels of a finished picture together.
    static func joined(_ levels: [Sheet]) -> Sheet {
        var now = levels.last!
        for level in levels.dropLast().reversed() {
            let large = now.doubled(level.width, level.height), (target, detail, width) = (large.pixels, level.pixels, level.width)
            rows(level.height) { y in for i in y * width..<(y + 1) * width { target[i] += detail[i] } }
            now = large
        }
        return now
    }
}
