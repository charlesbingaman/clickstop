import Foundation
import Shoots
import Words

/// Copies chosen photos to another folder, for a client, a drive or another program.
/// The photos in the library stay as they are, and nothing in the other folder is replaced.
public struct PhotoCopies: Sendable {
    public enum Files: String, CaseIterable, Codable, Sendable {
        case all = "RAW and JPEG", raw = "RAW Only", finished = "JPEG Only"
    }

    public struct Result: Equatable, Sendable {
        /// Photos, not files.
        public var copied = 0
        /// Photos that were there before.
        public var known = 0
        /// Photos without a file of the kind that was asked for.
        public var missing = 0
        public var failed: [String] = []
        /// The first few new files, for showing them in the Finder.
        public var newest: [URL] = []
        /// Where each photo that was copied is now, both without an ending, as marks are kept.
        public var arrived: [URL: URL] = [:]
        /// Every file that is new, for taking all of it back.
        public var files: [URL] = []
        /// What happened to them, as in "12 photos copied".
        public var deed = "copied"
        public init() {}

        /// "12 photos copied, 3 were there already"
        public var summary: String {
            // "1 photo exported": a whole sentence for each deed, because the words change places in other languages.
            var parts = [copied == 1 ? loc(key: "1 photo \(deed)") : loc(key: "%@ photos \(deed)", "\(copied)")]
            if known > 0 { parts.append(known == 1 ? loc("1 was there already") : loc("\(known) were there already")) }
            if missing > 0 { parts.append(loc("\(missing) had no such file")) }
            if !failed.isEmpty { parts.append(loc(key: "%@ could not be \(deed)", "\(failed.count)")) }
            return parts.joined(separator: ", ")
        }
    }

    public var folder: URL
    public var files: Files
    /// Writes flags, stars, colors, captions and keywords into a small file beside each RAW, where Adobe's programs and others look for them.
    public var writesMarks: Bool

    public init(folder: URL, files: Files = .all, writesMarks: Bool = true) {
        (self.folder, self.files, self.writesMarks) = (folder, files, writesMarks)
    }

    /// - Parameters:
    ///   - words: the caption and keywords, if they should go along.
    ///   - subfolder: where inside the folder the photo goes. Empty for the folder itself.
    ///   - drawn: makes a JPEG of the photo with the drawing on it, which goes beside the copy.
    ///   - adjusted: makes a JPEG of the photo as it is adjusted, which goes beside it too.
    public func copy(_ photo: PhotoRecord, marks: PhotoMarks, words: PhotoDescription? = nil, subfolder: String = "", drawn: (() throws -> Data)? = nil,
                     adjusted: (() throws -> Data)? = nil, into result: inout Result) {
        let wanted = photo.files.filter { file in
            switch files {
            case .all: return true
            case .raw: return PhotoKinds.isRaw(file)
            case .finished: return !PhotoKinds.isRaw(file)
            }
        }
        guard !wanted.isEmpty else { return result.missing += 1 }
        let target = subfolder.isEmpty ? folder : folder.appendingPathComponent(subfolder, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            // Photos of two shoots can have the same name. All files of one photo keep sharing theirs.
            var name = photo.name, number = 2
            while true {
                let places = wanted.map { target.appendingPathComponent(name).appendingPathExtension($0.pathExtension) }
                let states = zip(wanted, places).map(Self.state)
                if states.contains(.other) {
                    name = "\(photo.name) \(number)"
                    number += 1
                    continue
                }
                for ((file, place), state) in zip(zip(wanted, places), states) where state == .free {
                    // Notes first: if they fail, as on a full drive, the next try makes both. A RAW that is there would pass for done.
                    let notes = PhotoKinds.isRaw(file) ? try addNotes(of: file, marks, words, beside: place) : nil
                    try Self.copy(file, to: place)
                    result.files += [place, notes].compactMap { $0 }
                    if result.newest.count < 20 { result.newest.append(place) }
                }
                let made = try [(drawn, "drawing"), (adjusted, "adjusted")].compactMap { make, word in try make.flatMap { try Self.add($0(), named: "\(name) \(word)", in: target) } }
                result.newest += made.prefix(max(20 - result.newest.count, 0))
                result.files += made
                guard states.contains(.free) || !made.isEmpty else { return result.known += 1 }
                result.arrived[photo.id] = target.appendingPathComponent(name)
                return result.copied += 1
            }
        } catch {
            result.failed.append(photo.name)
        }
    }

    /// Writes a JPEG that was made here. An older one stays, and the new one gets a number. Nil if the same one is there already.
    /// - Parameter isSame: whether two files hold the same photo, though not every byte is the same.
    public static func add(_ picture: Data, named name: String, in folder: URL, isSame: (Data, Data) -> Bool = { $0 == $1 }) throws -> URL? {
        for number in 1... {
            let place = folder.appendingPathComponent(number == 1 ? name : "\(name) \(number)").appendingPathExtension("jpg")
            guard let there = size(of: place) else {
                let part = folder.appendingPathComponent(".\(UUID().uuidString).part")
                do {
                    try picture.write(to: part)
                    try FileManager.default.moveItem(at: part, to: place)
                } catch {
                    try? FileManager.default.removeItem(at: part)
                    throw error
                }
                return place
            }
            if there == picture.count, try isSame(Data(contentsOf: place), picture) { return nil }
        }
        return nil
    }

    private enum State { case free, same, other }

    private static func state(_ file: URL, _ place: URL) -> State {
        guard let there = size(of: place) else { return .free }
        // Two photos can share a name and a length. Calling one the other would leave it out unnoticed.
        return there == size(of: file) && FileManager.default.contentsEqual(atPath: file.path, andPath: place.path) ? .same : .other
    }

    private static func size(of file: URL) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int
    }

    /// Under another name until it is whole, so that a full drive or a pulled cable leaves no half photo.
    private static func copy(_ file: URL, to place: URL) throws {
        let part = place.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).part")
        do {
            try FileManager.default.copyItem(at: file, to: part)
            guard size(of: part) == size(of: file) else { throw CocoaError(.fileWriteUnknown) }
            // This fails if something took the name in the meantime.
            try FileManager.default.moveItem(at: part, to: place)
        } catch {
            try? FileManager.default.removeItem(at: part)
            throw error
        }
    }

    /// Notes that are there already say more than the marks alone, so they come along as they are.
    private func addNotes(of file: URL, _ marks: PhotoMarks, _ words: PhotoDescription?, beside copy: URL) throws -> URL? {
        let notes = copy.deletingPathExtension().appendingPathExtension("xmp")
        guard !FileManager.default.fileExists(atPath: notes.path) else { return nil }
        let own = file.deletingPathExtension().appendingPathExtension("xmp")
        // The sandbox opens only the files that were pasted, and not what lies beside them.
        if FileManager.default.isReadableFile(atPath: own.path) {
            try Self.copy(own, to: notes)
            return notes
        }
        guard writesMarks, !marks.isEmpty || words?.isEmpty == false else { return nil }
        try Data(marks.xmp(with: words).utf8).writeNew(to: notes)
        return notes
    }
}

extension PhotoMarks {
    /// As Lightroom Classic writes them since version 13.2. Older programs know the stars and the color.
    func xmp(with words: PhotoDescription? = nil) -> String {
        let words = words.map { PhotoNotes(caption: $0.caption, keywords: $0.keywords.joined(separator: ",")).words } ?? ""
        var values = words.isEmpty ? [] : ["xmlns:dc=\"http://purl.org/dc/elements/1.1/\""]
        if stars > 0 { values.append("xmp:Rating=\"\(stars)\"") } else if flag == .reject { values.append("xmp:Rating=\"-1\"") }
        if let color { values.append("xmp:Label=\"\(color.rawValue.capitalized)\"") }
        switch flag {
        case .pick: values += ["xmpDM:pick=\"1\"", "xmpDM:good=\"True\""]
        case .reject: values += ["xmpDM:pick=\"-1\"", "xmpDM:good=\"False\""]
        case nil: break
        }
        return """
        <?xpacket begin="\u{FEFF}" id="W5M0MpCehiHzreSzNTczkc9d"?>
        <x:xmpmeta xmlns:x="adobe:ns:meta/">
         <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
          <rdf:Description rdf:about=""
            xmlns:xmp="http://ns.adobe.com/xap/1.0/"
            xmlns:xmpDM="http://ns.adobe.com/xmp/1.0/DynamicMedia/"
            \(values.joined(separator: "\n    "))\(words.isEmpty ? "/>" : ">\n\(words)  </rdf:Description>")
         </rdf:RDF>
        </x:xmpmeta>
        <?xpacket end="w"?>

        """
    }
}
