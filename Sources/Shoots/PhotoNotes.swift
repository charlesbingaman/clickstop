import Foundation

/// What photographers write into every photo of a shoot. RAW files get it in a file beside
/// them, as Adobe's programs do, so the photo itself is never changed.
public struct PhotoNotes: Codable, Equatable, Sendable {
    public var creator = ""
    /// Empty for the usual line, which is made from the name and the year.
    public var copyright = ""
    /// May contain {shoot}, {set} and {year}.
    public var caption = ""
    /// Separated by commas.
    public var keywords = ""

    public init(creator: String = "", copyright: String = "", caption: String = "", keywords: String = "") {
        self.creator = creator
        self.copyright = copyright
        self.caption = caption
        self.keywords = keywords
    }

    public var isEmpty: Bool { [creator, copyright, caption, keywords].allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty } }

    public var keywordList: [String] {
        var seen: Set<String> = []
        return keywords.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    /// The usual line, such as "© 2026 A Name". Empty without a name.
    public static func copyrightLine(creator: String, year: String) -> String {
        let name = creator.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "" : "© \(year) \(name)"
    }

    /// Whether the line is the usual one, for any year. It then keeps up with the name and the year.
    private var hasUsualCopyright: Bool {
        let line = copyright.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return true }
        let parts = line.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count > 1 else { return false }
        let year = String(parts[1])
        guard year == "{year}" || (year.count == 4 && year.allSatisfy(\.isNumber)) else { return false }
        return line == Self.copyrightLine(creator: creator, year: year)
    }

    /// The part that stays the same from one shoot to the next: the photographer and the copyright. Nil without either.
    public var credit: PhotoNotes? {
        let new = PhotoNotes(creator: creator.trimmingCharacters(in: .whitespacesAndNewlines),
                             copyright: hasUsualCopyright ? "" : copyright.trimmingCharacters(in: .whitespacesAndNewlines))
        return new.isEmpty ? nil : new
    }

    /// The same caption and keywords with another photographer and copyright. Nil when nothing is left.
    public func credited(to credit: PhotoNotes?) -> PhotoNotes? {
        let new = PhotoNotes(creator: credit?.creator ?? "", copyright: credit?.copyright ?? "", caption: caption, keywords: keywords)
        return new.isEmpty ? nil : new
    }

    /// With the names of the shoot put in, and on one line each.
    public func filled(for shoot: Shoot) -> PhotoNotes {
        func fill(_ text: String) -> String {
            [("{shoot}", shoot.title), ("{set}", shoot.setTitle), ("{year}", String(shoot.day.prefix(4)))]
                .reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
                .components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        }
        let creator = fill(creator), typed = fill(copyright)
        let copyright = typed.isEmpty ? Self.copyrightLine(creator: creator, year: String(shoot.day.prefix(4))) : typed
        return PhotoNotes(creator: creator, copyright: copyright, caption: fill(caption), keywords: fill(keywords))
    }

    // MARK: Beside a RAW

    /// Writes the notes beside a RAW file. A file that is already there is left as it is.
    /// - Returns: the new file, or nil when nothing was written.
    @discardableResult
    public func write(beside photo: URL, in shoot: Shoot) throws -> URL? {
        guard !isEmpty, ["cr3", "cr2", "crw"].contains(photo.pathExtension.lowercased()) else { return nil }
        let sidecar = photo.deletingPathExtension().appendingPathExtension("xmp")
        guard !FileManager.default.fileExists(atPath: sidecar.path) else { return nil }
        try Data(filled(for: shoot).xmp.utf8).write(to: sidecar, options: .withoutOverwriting)
        return sidecar
    }

    /// The caption and keywords as they stand between the lines of an XMP file.
    package var words: String {
        Self.list("dc:description", "Alt", [caption], language: true) + Self.list("dc:subject", "Bag", keywordList)
    }

    private static func list(_ name: String, _ kind: String, _ items: [String], language: Bool = false) -> String {
        let items = items.filter { !$0.isEmpty }
        guard !items.isEmpty else { return "" }
        let lines = items.map { "     <rdf:li\(language ? " xml:lang=\"x-default\"" : "")>\(escaped($0))</rdf:li>\n" }.joined()
        return "   <\(name)>\n    <rdf:\(kind)>\n\(lines)    </rdf:\(kind)>\n   </\(name)>\n"
    }

    var xmp: String {
        """
        <?xpacket begin="\u{FEFF}" id="W5M0MpCehiHzreSzNTczkc9d"?>
        <x:xmpmeta xmlns:x="adobe:ns:meta/">
         <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
          <rdf:Description rdf:about=""
            xmlns:dc="http://purl.org/dc/elements/1.1/"
            xmlns:xmpRights="http://ns.adobe.com/xap/1.0/rights/"\(copyright.isEmpty ? "" : "\n    xmpRights:Marked=\"True\"")>

        """ + Self.list("dc:creator", "Seq", [creator]) + Self.list("dc:rights", "Alt", [copyright], language: true) + words + """
          </rdf:Description>
         </rdf:RDF>
        </x:xmpmeta>
        <?xpacket end="w"?>

        """
    }

    private static func escaped(_ text: String) -> String {
        [("&", "&amp;"), ("<", "&lt;"), (">", "&gt;"), ("\"", "&quot;")].reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
            .filter { $0 == "\t" || !($0.asciiValue.map { $0 < 32 } ?? false) }
    }
}
