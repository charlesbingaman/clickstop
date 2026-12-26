import CoreGraphics
import Foundation
import Library

/// A photo to look at and judge, wherever it is: in a folder, or still on the camera's card.
struct CullItem: Identifiable {
    var record: PhotoRecord
    /// Gives the picture of a photo that is not a file yet, at most this many pixels long. Nil reads the file.
    var picture: (@Sendable (_ maxPixels: Int) async -> CGImage?)?

    /// Its marks are kept under this address.
    var id: URL { record.id }
    var name: String { record.name }
    /// The RAW that its exposure and white balance come from. Nil if a JPEG stands for the photo, or if it is not a file yet.
    var rawFile: URL? { picture == nil ? record.shown.flatMap { PhotoKinds.isRaw($0) ? $0 : nil } : nil }

    init(_ record: PhotoRecord, picture: (@Sendable (_ maxPixels: Int) async -> CGImage?)? = nil) {
        self.record = record
        self.picture = picture
    }

    /// Opened away from the main thread.
    nonisolated func image(maxPixels: Int) async -> CGImage? {
        if let picture { return await picture(maxPixels) }
        return record.shown.flatMap { PhotoDecoder.picture(of: $0, maxPixels: maxPixels) }
    }
}
