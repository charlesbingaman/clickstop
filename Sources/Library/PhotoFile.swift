import Foundation

/// A photo's notes, and where the pictures inside the file are. A RAW file carries finished JPEGs
/// of itself, up to full size. Showing those takes a fraction of the time that developing the RAW does.
public struct PhotoFile: Sendable {
    /// Bytes of the file that are a JPEG of their own.
    public struct Picture: Equatable, Sendable {
        public let offset, count: Int
        /// As stored, before it is turned upright. Nil if the file does not say.
        public let longSide: Int?
    }

    public private(set) var facts = PhotoFacts()
    /// Smallest first.
    public private(set) var pictures: [Picture] = []
    /// False when only macOS can open the file, so there are no notes here either.
    public private(set) var isUnderstood = false
    /// What the sensor gives for gray in the white balance the camera chose, as red, green and blue. Only from Canon's RAW files, and from a CR3
    /// only with `init(lightOf:)`.
    public private(set) var neutral: SIMD3<Double>?
    private let isLit: Bool
    /// Only if they were asked for.
    private(set) var details: PhotoDetails?

    public init?(_ url: URL) { self.init(url, isDetailed: false) }

    /// Reads the white balance too. A CR3 has it far behind, after the pictures.
    public init?(lightOf url: URL) {
        guard let source = ByteSource(url) else { return nil }
        self.init(source, false, isLit: true)
    }

    init?(_ url: URL, isDetailed: Bool) {
        guard let source = ByteSource(url) else { return nil }
        self.init(source, isDetailed)
    }

    public init(_ data: Data) { self.init(ByteSource(data), false) }
    init(lightOf data: Data) { self.init(ByteSource(data), false, isLit: true) }
    init(_ data: Data, isDetailed: Bool) { self.init(ByteSource(data), isDetailed) }

    private init(_ source: ByteSource, _ isDetailed: Bool, isLit: Bool = false) {
        self.isLit = isLit
        if isDetailed { details = PhotoDetails() }
        guard let start = source.read(at: 0, count: 12) else { return }
        if start.starts(with: [0xFF, 0xD8]) {
            readJPEG(source)
        } else if start[4..<12] == Data("ftypcrx ".utf8) {
            readCR3(source)
        } else if start.starts(with: [0x49, 0x49, 0x2A, 0]), start[8..<10] == Data("CR".utf8) {
            readTIFF(source)
        } else if start.starts(with: [0x49, 0x49, 0x2A, 0]) {
            // Sony has no mark of its own at the front, and other makers use this layout too.
            readTIFF(source)
            guard isSony else {
                forget()
                return
            }
        } else {
            return
        }
        isUnderstood = true
        facts.turnUpright()
        pictures.sort { $0.count < $1.count }
    }

    /// The smallest picture that fills this many pixels, or else the largest there is.
    public func picture(filling pixels: Int) -> Picture? {
        pictures.first { ($0.longSide ?? 0) >= pixels } ?? pictures.last
    }

    /// The picture to show at this size, or at full size for nil. Nil if the ones inside are too small for that: many RAW files
    /// from Sony carry only one of 1,616 pixels, and must be developed to be seen in full.
    public func picture(showing pixels: Int?) -> Picture? {
        guard let found = picture(filling: pixels ?? .max) else { return nil }
        guard let have = found.longSide, let whole = facts.width.map({ max($0, facts.height ?? 0) }) else { return found }
        return have * 10 >= min(whole, pixels.map { min($0, 1000) } ?? .max) * 9 ? found : nil
    }

    /// The bytes of one picture.
    public static func data(of picture: Picture, in url: URL) -> Data? {
        ByteSource(url)?.read(at: picture.offset, count: picture.count)
    }

    // MARK: JPEG

    private mutating func readJPEG(_ source: ByteSource) {
        var place = 2
        while let head = source.read(at: place, count: 4), head[0] == 0xFF {
            let kind = head[1]
            if kind == 0xFF { place += 1; continue }
            let length = Int(head[2]) << 8 | Int(head[3])
            // The picture itself starts here, so there are no more notes.
            if kind == 0xDA || kind == 0xD9 || length < 2 { break }
            if kind == 0xE1, let part = source.read(at: place + 4, count: length - 2), part.starts(with: Data("Exif\0\0".utf8)),
               let block = TIFFBlock(Data(part.dropFirst(6))) {
                readTables(block, source, at: place + 10)
            } else if [0xC0, 0xC1, 0xC2].contains(kind), let part = source.read(at: place + 4, count: 5) {
                facts.height = Int(part[1]) << 8 | Int(part[2])
                facts.width = Int(part[3]) << 8 | Int(part[4])
            }
            place += 2 + length
        }
        pictures.append(Picture(offset: 0, count: source.count, longSide: facts.width.map { max($0, facts.height ?? 0) }))
    }

    // MARK: CR2 and ARW

    private var isSony: Bool { ["ILCE-", "ILX-", "ILME-", "ZV-", "NEX-", "DSC-", "SLT-", "DSLR-A"].contains { facts.camera?.hasPrefix($0) == true } }

    private mutating func forget() { (facts, pictures, details) = (PhotoFacts(), [], details.map { _ in PhotoDetails() }) }

    private mutating func readTIFF(_ source: ByteSource) {
        // The notes sit at the front, before the pictures.
        guard let front = source.read(at: 0, count: min(source.count, 512 * 1024)), let block = TIFFBlock(front) else { return }
        readTables(block, source, at: 0)
    }

    /// The main table with its Exif and maker notes, and the table for the thumbnail.
    private mutating func readTables(_ block: TIFFBlock, _ source: ByteSource, at base: Int) {
        let (main, next) = block.table(at: block.firstTable)
        facts.readMain(block, main)
        details?.readMain(block, main)
        if let place = block.integer(main[0x8769]) {
            let exif = block.table(at: place).tags
            facts.readExif(block, exif)
            details?.readExif(block, exif, camera: facts.camera)
            if let notes = exif[0x927C], facts.camera?.contains("Canon") == true {
                let canon = block.table(at: notes.place).tags
                facts.readCanon(block, canon)
                readNeutral(block, canon)
                details?.readCanon(block, canon)
            }
        }
        // In a CR2 the first table is a full-size JPEG in one strip.
        if block.integer(main[0x0103]) == 6 {
            add(block.integer(main[0x0111]), block.integer(main[0x0117]),
                block.integer(main[0x0100]).map { max($0, block.integer(main[0x0101]) ?? 0) }, in: source)
        }
        // A Sony RAW has its preview here. The camera does not say how large it is, but the JPEG does.
        if base == 0 { addMeasured(block, main, in: source) }
        if let next {
            let (small, another) = block.table(at: next)
            add(block.integer(small[0x0201]).map { base + $0 }, block.integer(small[0x0202]), 160, in: source)
            // Newer ones have one at full size too.
            if base == 0, let another { addMeasured(block, block.table(at: another).tags, in: source) }
        }
    }

    /// How much red, green, green and blue are raised so that gray is gray. Where that is written depends on the size of the table, which changes with the camera's age.
    private mutating func readNeutral(_ block: TIFFBlock, _ tags: TIFFBlock.Tags) {
        guard let entry = tags[0x4001], entry.type == 3 else { return }
        let start = switch entry.count {
        case 796, 1273, 1275, 1312, 1313, 1316, 1506, 1560, 1592, 1353, 1602: 0x3F
        case 1816, 1820, 1824: 0x47
        case 2024, 3656: 0x55
        case 3973, 3778, 4528, 3447: 0x69
        default: -1
        }
        guard start > 0 else { return }
        let levels = (0..<4).compactMap { block.number(entry, start + $0) }
        guard levels.count == 4, levels.allSatisfy({ (200...16_000).contains($0) }), abs(levels[1] - levels[2]) <= levels[1] / 20 else { return }
        neutral = SIMD3(levels[1] / levels[0], 1, levels[1] / levels[3])
    }

    private mutating func addMeasured(_ block: TIFFBlock, _ tags: TIFFBlock.Tags, in source: ByteSource) {
        guard let offset = block.integer(tags[0x0201]), let count = block.integer(tags[0x0202]) else { return }
        add(offset, count, Self.longSide(ofJPEGAt: offset, in: source), in: source)
    }

    private static func longSide(ofJPEGAt start: Int, in source: ByteSource) -> Int? {
        var place = start + 2
        for _ in 0..<32 {
            guard let head = source.read(at: place, count: 9).map([UInt8].init), head[0] == 0xFF, head[1] != 0xDA else { return nil }
            func number(_ index: Int) -> Int { Int(head[index]) << 8 | Int(head[index + 1]) }
            if [0xC0, 0xC1, 0xC2].contains(head[1]) { return max(number(5), number(7)) }
            place += 2 + max(number(2), 2)
        }
        return nil
    }

    // MARK: CR3

    static let canonNotes = Data([0x85, 0xC0, 0xB6, 0x87, 0x82, 0x0F, 0x11, 0xE0, 0x81, 0x11, 0xF4, 0xCE, 0x46, 0x2B, 0x6A, 0x48])
    static let canonPreview = Data([0xEA, 0xF4, 0x2B, 0x5E, 0x1C, 0x98, 0x4B, 0x88, 0xB9, 0xFB, 0xB7, 0xDC, 0x40, 0x6E, 0x4D, 0x16])

    private mutating func readCR3(_ source: ByteSource) {
        var place = 0
        while let head = source.read(at: place, count: min(48, source.count - place)), let box = Box(ByteBlock(head), at: 0) {
            let size = box.size == 0 ? source.count - place : box.size
            guard size >= box.header else { return }
            if box.name == "moov", size < 8_000_000, let data = source.read(at: place, count: size) {
                readMovie(ByteBlock(data), at: place, box.header, source)
            } else if box.name == "uuid", head.count >= 48, head[box.header..<box.header + 16] == Self.canonPreview {
                // The box, its name, eight bytes, and then the preview's own box.
                let start = box.header + 24
                if let inner = source.read(at: place + start, count: 24).map({ ByteBlock($0) }), inner.text(4, 4) == "PRVW",
                   let width = inner.u16(14), let height = inner.u16(16), let count = inner.u32(20) {
                    add(place + start + 24, count, max(width, height), in: source)
                }
            } else if box.name == "mdat" {
                return
            }
            place += size
        }
    }

    private mutating func readMovie(_ block: ByteBlock, at base: Int, _ header: Int, _ source: ByteSource) {
        var isFirstTrack = true
        for box in Box.list(in: block, from: header, to: block.count) {
            if box.name == "uuid", box.body + 16 <= box.end, block.data[box.body..<box.body + 16] == Self.canonNotes {
                for note in Box.list(in: block, from: box.body + 16, to: box.end) { readNote(note, block, base, source) }
            } else if box.name == "trak", isFirstTrack {
                isFirstTrack = false
                readFullSize(box, block, source)
            } else if box.name == "trak", isLit {
                readTimed(box, block, source)
            }
        }
    }

    private mutating func readNote(_ note: Box, _ block: ByteBlock, _ base: Int, _ source: ByteSource) {
        if note.name == "THMB" {
            guard let width = block.u16(note.start + 12), let count = block.u32(note.start + 16) else { return }
            // Canon has used two forms of this box, with 24 or 20 bytes before the picture.
            for start in [24, 20] where block.u16(note.start + start) == 0xFFD8 {
                return add(base + note.start + start, count, width, in: source)
            }
        } else if note.name.hasPrefix("CMT"), let tiff = TIFFBlock(Data(block.data[note.body..<note.end])) {
            let tags = tiff.table(at: tiff.firstTable).tags
            switch note.name {
            case "CMT1":
                facts.readMain(tiff, tags)
                details?.readMain(tiff, tags)
            case "CMT2":
                facts.readExif(tiff, tags)
                details?.readExif(tiff, tags, camera: facts.camera)
            case "CMT3":
                facts.readCanon(tiff, tags)
                readNeutral(tiff, tags)
                details?.readCanon(tiff, tags)
            default: break
            }
        }
    }

    /// The first track is a JPEG of the whole photo.
    private mutating func readFullSize(_ track: Box, _ block: ByteBlock, _ source: ByteSource) {
        let place = Self.place(of: track, block)
        add(place.offset, place.count, facts.width.map { max($0, facts.height ?? 0) }, in: source)
    }

    /// One track has notes of the moment of the shot, as in a movie. Some of them are maker notes, with the white balance.
    private mutating func readTimed(_ track: Box, _ block: ByteBlock, _ source: ByteSource) {
        let place = Self.place(of: track, block)
        guard place.kind == "CTMD", let offset = place.offset, let count = place.count, count < 4_000_000, let data = source.read(at: offset, count: count) else { return }
        func number(_ place: Int) -> Int { data.count >= place + 4 ? (0..<4).reduce(0) { $0 | Int(data[place + $1]) << (8 * $1) } : 0 }
        var record = 0
        while record + 12 <= data.count, neutral == nil {
            let end = record + number(record), kind = Int(data[record + 4])
            guard end >= record + 12, end <= data.count else { return }
            var part = record + 12
            while (7...9).contains(kind), part + 8 <= end {
                let next = part + number(part)
                guard next > part + 8, next <= end else { break }
                if number(part + 4) == 0x927C, let tiff = TIFFBlock(Data(data[part + 8..<next])) { readNeutral(tiff, tiff.table(at: tiff.firstTable).tags) }
                part = next
            }
            record = end
        }
    }

    /// Where the first part of a track is, and what kind it is.
    private static func place(of track: Box, _ block: ByteBlock) -> (kind: String?, offset: Int?, count: Int?) {
        var inside = track, kind: String?, offset: Int?, count: Int?
        for name in ["mdia", "minf", "stbl"] {
            guard let next = Box.list(in: block, from: inside.body, to: inside.end).first(where: { $0.name == name }) else { return (nil, nil, nil) }
            inside = next
        }
        for box in Box.list(in: block, from: inside.body, to: inside.end) {
            switch box.name {
            case "stsd": kind = block.text(box.body + 12, 4)
            case "stsz": count = block.u32(box.body + 4).flatMap { $0 > 0 ? $0 : block.u32(box.body + 12) }
            case "co64": offset = block.u64(box.body + 8)
            case "stco": offset = block.u32(box.body + 8)
            default: break
            }
        }
        return (kind, offset, count)
    }

    /// Takes a picture on only if there really is a JPEG in that place.
    private mutating func add(_ offset: Int?, _ count: Int?, _ longSide: Int?, in source: ByteSource) {
        guard let offset, let count, count > 100, offset <= source.count - count,
              source.read(at: offset, count: 2) == Data([0xFF, 0xD8]) else { return }
        pictures.append(Picture(offset: offset, count: count, longSide: longSide))
    }

    /// One labeled part of a CR3 file. All places are counted from the start of the block.
    private struct Box {
        let name: String
        let start, header, size: Int
        var body: Int { start + header }
        var end: Int { start + size }

        init?(_ block: ByteBlock, at place: Int) {
            guard var size = block.u32(place), let name = block.text(place + 4, 4) else { return nil }
            var header = 8
            if size == 1 {
                guard let long = block.u64(place + 8) else { return nil }
                (size, header) = (long, 16)
            }
            // A damaged file can give any number, and adding to the largest ones would end the app.
            guard size <= .max / 2 else { return nil }
            (self.name, start, self.header, self.size) = (name, place, header, size)
        }

        static func list(in block: ByteBlock, from start: Int, to end: Int) -> [Box] {
            var boxes: [Box] = []
            var place = start
            while place + 8 <= end, let box = Box(block, at: place), box.size >= box.header, box.end <= end {
                boxes.append(box)
                place = box.end
            }
            return boxes
        }
    }
}
