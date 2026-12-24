/// As many equations as unknowns.
enum Equations {
    /// Nil if there is no single answer.
    static func solve(_ matrix: [Double], _ right: [Double]) -> [Double]? {
        let size = right.count
        var m = matrix, r = right
        for column in 0..<size {
            guard let pivot = (column..<size).max(by: { abs(m[$0 * size + column]) < abs(m[$1 * size + column]) }), abs(m[pivot * size + column]) > 1e-9 else { return nil }
            if pivot != column {
                for c in 0..<size { m.swapAt(pivot * size + c, column * size + c) }
                r.swapAt(pivot, column)
            }
            for row in 0..<size where row != column {
                let part = m[row * size + column] / m[column * size + column]
                for c in column..<size { m[row * size + c] -= part * m[column * size + c] }
                r[row] -= part * r[column]
            }
        }
        return (0..<size).map { r[$0] / m[$0 * size + $0] }
    }
}
