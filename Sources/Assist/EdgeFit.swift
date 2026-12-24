/// Fits a rough mask to the edges of the photo below it. A mask from a model has far fewer pixels than the photo,
/// and shows as small steps once it is enlarged.
public enum EdgeFit {
    /// The mask follows the photo wherever the photo has an edge, and is smooth where it has none.
    /// - Parameters:
    ///   - mask: from 0 behind to 1 in front, with as many values as the photo has pixels, from the top left.
    ///   - tones: how light the photo is there, from 0 to 1.
    ///   - reach: how far the rough mask may be off, in pixels.
    public static func fit(_ mask: [Float], to tones: [Float], width: Int, height: Int, reach: Int) -> [Float] {
        precondition(mask.count == width * height && tones.count == mask.count)
        let count = mask.count, photo = Layer(width: width, height: height, values: tones), rough = Layer(width: width, height: height, values: mask)
        let tone = photo.blurred(reach), level = rough.blurred(reach)
        var both = rough, squares = photo
        for i in 0..<count {
            both.values[i] = mask[i] * tones[i]
            squares.values[i] = tones[i] * tones[i]
        }
        both = both.blurred(reach)
        squares = squares.blurred(reach)
        // Around each pixel the mask is taken as the photo's tones times a slope plus a base.
        var slope = both, base = both
        for i in 0..<count {
            let spread = squares.values[i] - tone.values[i] * tone.values[i]
            slope.values[i] = (both.values[i] - tone.values[i] * level.values[i]) / (max(spread, 0) + 0.0004)
            base.values[i] = level.values[i] - slope.values[i] * tone.values[i]
        }
        slope = slope.blurred(reach)
        base = base.blurred(reach)
        var result = mask
        for i in 0..<count {
            // Steeper than it came out, and a hair further in, so that no line of the old background stays around the subject.
            result[i] = min(max((slope.values[i] * tones[i] + base.values[i] - 0.55) * 1.8 + 0.5, 0), 1)
        }
        return result
    }
}
