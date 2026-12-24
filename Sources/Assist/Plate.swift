import Foundation

/// A small copy of a photo to measure, as amounts of light instead of the steps a JPEG stores.
public struct Plate: Sendable {
    public let width, height: Int
    public private(set) var red, green, blue: [Float]

    /// - Parameter pixels: red, green, blue and an unused byte for each pixel in sRGB, from the top left.
    public init(width: Int, height: Int, pixels: UnsafeBufferPointer<UInt8>) {
        precondition(pixels.count >= width * height * 4)
        (self.width, self.height) = (width, height)
        let count = width * height
        (red, green, blue) = ([Float](repeating: 0, count: count), [Float](repeating: 0, count: count), [Float](repeating: 0, count: count))
        for i in 0..<count {
            red[i] = Self.light[Int(pixels[i * 4])]
            green[i] = Self.light[Int(pixels[i * 4 + 1])]
            blue[i] = Self.light[Int(pixels[i * 4 + 2])]
        }
    }

    public init(width: Int, height: Int, red: [Float], green: [Float], blue: [Float]) {
        precondition([red, green, blue].allSatisfy { $0.count == width * height })
        (self.width, self.height, self.red, self.green, self.blue) = (width, height, red, green, blue)
    }

    static let light: [Float] = (0..<256).map { step in
        let value = Float(step) / 255
        return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }

    /// Brightness as the eye sees it, from 0 to 1.
    var tones: Layer {
        var values = [Float](repeating: 0, count: width * height)
        for i in values.indices { values[i] = cbrt(0.2126 * red[i] + 0.7152 * green[i] + 0.0722 * blue[i]) }
        return Layer(width: width, height: height, values: values)
    }
}

/// One value for each pixel.
struct Layer: Sendable {
    let width, height: Int
    var values: [Float]

    /// Half as wide and high.
    func halved() -> Layer {
        let (w, h) = (width / 2, height / 2)
        var small = [Float](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                let i = y * 2 * width + x * 2
                small[y * w + x] = (values[i] + values[i + 1] + values[i + width] + values[i + width + 1]) / 4
            }
        }
        return Layer(width: w, height: h, values: small)
    }

    /// Weighed with one set of numbers along the rows and another along the columns. The border stays empty.
    func filtered(_ row: [Float], _ column: [Float]) -> [Float] {
        let reach = row.count / 2
        var across = [Float](repeating: 0, count: values.count), result = across
        guard width > 2 * reach, height > 2 * reach else { return result }
        values.withUnsafeBufferPointer { from in
            across.withUnsafeMutableBufferPointer { to in
                for (part, weight) in row.enumerated() where weight != 0 {
                    for y in 0..<height {
                        let start = y * width
                        for x in reach..<width - reach { to[start + x] += weight * from[start + x + part - reach] }
                    }
                }
            }
        }
        across.withUnsafeBufferPointer { from in
            result.withUnsafeMutableBufferPointer { to in
                for y in reach..<height - reach {
                    for (part, weight) in column.enumerated() where weight != 0 {
                        let (start, other) = (y * width, (y + part - reach) * width)
                        for x in 0..<width { to[start + x] += weight * from[other + x] }
                    }
                }
            }
        }
        return result
    }

    /// The mean of the square around each pixel. The time does not depend on its size.
    func blurred(_ radius: Int) -> Layer {
        guard radius > 0 else { return self }
        var across = [Float](repeating: 0, count: values.count), result = across
        values.withUnsafeBufferPointer { from in
            across.withUnsafeMutableBufferPointer { to in
                for y in 0..<height {
                    let row = y * width
                    var sum: Float = 0
                    for x in 0..<min(radius, width) { sum += from[row + x] }
                    for x in 0..<width {
                        if x + radius < width { sum += from[row + x + radius] }
                        if x - radius - 1 >= 0 { sum -= from[row + x - radius - 1] }
                        to[row + x] = sum / Float(min(x + radius, width - 1) - max(x - radius, 0) + 1)
                    }
                }
            }
        }
        across.withUnsafeBufferPointer { from in
            result.withUnsafeMutableBufferPointer { to in
                var sums = [Float](repeating: 0, count: width)
                for y in 0..<min(radius, height) { for x in 0..<width { sums[x] += from[y * width + x] } }
                for y in 0..<height {
                    if y + radius < height { for x in 0..<width { sums[x] += from[(y + radius) * width + x] } }
                    if y - radius - 1 >= 0 { for x in 0..<width { sums[x] -= from[(y - radius - 1) * width + x] } }
                    let count = Float(min(y + radius, height - 1) - max(y - radius, 0) + 1)
                    for x in 0..<width { to[y * width + x] = sums[x] / count }
                }
            }
        }
        return Layer(width: width, height: height, values: result)
    }

    /// Only the shapes, whatever the light: how far each pixel is from its surroundings, for how much they vary.
    func shapes(_ radius: Int) -> Layer {
        let mean = blurred(radius)
        var squares = self
        for i in values.indices { squares.values[i] = values[i] * values[i] }
        let power = squares.blurred(radius)
        var result = self
        for i in values.indices {
            let spread = max(power.values[i] - mean.values[i] * mean.values[i], 0).squareRoot()
            result.values[i] = (values[i] - mean.values[i]) / (spread + 0.02)
        }
        return result
    }

    /// The value between pixels. Nil outside.
    @inline(__always) func value(_ x: Float, _ y: Float) -> Float? {
        guard x >= 0, y >= 0, x < Float(width - 1), y < Float(height - 1) else { return nil }
        let (left, top) = (Int(x), Int(y)), (dx, dy) = (x - Float(left), y - Float(top)), i = top * width + left
        return (values[i] * (1 - dx) + values[i + 1] * dx) * (1 - dy) + (values[i + width] * (1 - dx) + values[i + width + 1] * dx) * dy
    }
}
