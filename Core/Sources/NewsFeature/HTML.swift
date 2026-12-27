import Foundation
import Shared

/// The text between two tags, or a tag.
enum HTMLPiece {
    case text(Substring)
    /// The name is in lower case. The attributes are as the HTML has them.
    case tag(name: String, isEnd: Bool, attributes: Substring)
}

/// The text and the tags of some HTML, in order, without comments, scripts and styles. As in a browser, what has no end takes the rest
/// with it. So each byte is read once, whatever a website sends.
func pieces(of html: String) -> [HTMLPiece] {
    var html = html
    html.makeContiguousUTF8()
    let bytes = html.utf8
    var pieces: [HTMLPiece] = []
    var textStart = bytes.startIndex
    var position = bytes.startIndex

    /// Where the next `word` ends, with the case of letters ignored, or the end of the HTML without one.
    func end(of word: String, from start: String.Index) -> String.Index {
        let word = Array(word.utf8)
        var start = start
        while let first = bytes[start...].firstIndex(of: word[0]) {
            if bytes[first...].starts(with: word, by: { $0.inLowerCase == $1 }) { return bytes.index(first, offsetBy: word.count) }
            start = bytes.index(after: first)
        }
        return bytes.endIndex
    }

    /// The `>` of the tag whose attributes start here, or the end of the HTML without one. A `>` in a quoted value doesn't count.
    func endOfAttributes(from start: String.Index) -> String.Index {
        var index = start
        var canStartValue = false
        while index < bytes.endIndex, bytes[index] != UInt8(ascii: ">") {
            let byte = bytes[index]
            index = bytes.index(after: index)
            if byte == UInt8(ascii: "=") {
                canStartValue = true
            } else if canStartValue, byte == UInt8(ascii: "\"") || byte == UInt8(ascii: "'") {
                index = bytes[index...].firstIndex(of: byte).map(bytes.index(after:)) ?? bytes.endIndex
                canStartValue = false
            } else if byte > UInt8(ascii: " ") {
                canStartValue = false
            }
        }
        return index
    }

    while let open = bytes[position...].firstIndex(of: UInt8(ascii: "<")) {
        let inside = bytes[bytes.index(after: open)...]
        let isEnd = inside.first == UInt8(ascii: "/")
        let name = inside.dropFirst(isEnd ? 1 : 0)
        let isTag = name.first?.isLetter == true
        guard isTag || inside.first == UInt8(ascii: "!") || inside.first == UInt8(ascii: "?") else {
            // A "<" in the text.
            position = inside.startIndex
            continue
        }
        if textStart < open { pieces.append(.text(html[textStart..<open])) }

        if isTag {
            let nameEnd = name.firstIndex { !$0.isInTagName } ?? bytes.endIndex
            let close = endOfAttributes(from: nameEnd)
            let tag = html[name.startIndex..<nameEnd].lowercased()
            pieces.append(.tag(name: tag, isEnd: isEnd, attributes: html[nameEnd..<close]))
            position = close < bytes.endIndex ? bytes.index(after: close) : close
            if !isEnd, tag == "script" || tag == "style" { position = end(of: ">", from: end(of: "</\(tag)", from: position)) }
        } else {
            position = end(of: inside.starts(with: "!--".utf8) ? "-->" : ">", from: inside.startIndex)
        }
        textStart = position
    }
    if textStart < html.endIndex { pieces.append(.text(html[textStart...])) }
    return pieces
}

extension UInt8 {
    fileprivate var isLetter: Bool { (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(inLowerCase) }
    fileprivate var isInTagName: Bool { isLetter || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(self) || self == UInt8(ascii: "-") }
    fileprivate var inLowerCase: UInt8 { (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(self) ? self + 32 : self }
}

// MARK: - Text

/// The start of the text on one line, without tags: what the list shows for an item without a title. Nil when there is no text.
func firstWords(ofHTML html: String) -> String? {
    let text = pieces(of: String(html.prefix(20_000))).map { piece in
        switch piece {
        case .text(let text): decodingEntities(String(text))
        case .tag(let name, _, _): tagsBetweenWords.contains(name) ? " " : ""
        }
    }
    let words = oneLine(text.joined())
    return words.isEmpty ? nil : words
}

/// The tags that start a new line or a new cell in a browser.
private let tagsBetweenWords: Set = [
    "address", "article", "aside", "blockquote", "br", "dd", "div", "dl", "dt", "figcaption", "figure", "footer",
    "h1", "h2", "h3", "h4", "h5", "h6", "header", "hr", "li", "main", "nav", "ol", "p", "pre", "section", "table", "td", "th", "tr", "ul",
]

/// The text with the characters of its entities, such as `&amp;`, `&#8217;` and `&hellip;`. What is no entity stays.
func decodingEntities(_ text: String) -> String {
    let entity = /&(#?[a-zA-Z0-9]++);/.matchingSemantics(.unicodeScalar)
    return text.replacing(entity) { character(of: $0.1).map(String.init) ?? String($0.0) }
}

private func character(of entity: Substring) -> Character? {
    guard entity.first == "#" else { return namedCharacters[String(entity)] }
    let digits = entity.dropFirst()
    let code = digits.first?.lowercased() == "x" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
    guard let code, code != 0, let scalar = Unicode.Scalar(code) else { return nil }
    return Character(scalar)
}

private let namedCharacters: [String: Character] = {
    // The names of U+00A0 to U+00FF, in this order.
    let latin1 = """
        nbsp iexcl cent pound curren yen brvbar sect uml copy ordf laquo not shy reg macr
        deg plusmn sup2 sup3 acute micro para middot cedil sup1 ordm raquo frac14 frac12 frac34 iquest
        Agrave Aacute Acirc Atilde Auml Aring AElig Ccedil Egrave Eacute Ecirc Euml Igrave Iacute Icirc Iuml
        ETH Ntilde Ograve Oacute Ocirc Otilde Ouml times Oslash Ugrave Uacute Ucirc Uuml Yacute THORN szlig
        agrave aacute acirc atilde auml aring aelig ccedil egrave eacute ecirc euml igrave iacute icirc iuml
        eth ntilde ograve oacute ocirc otilde ouml divide oslash ugrave uacute ucirc uuml yacute thorn yuml
        """.split(whereSeparator: \.isWhitespace)
    var characters: [String: Character] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'",
        "ndash": "–", "mdash": "—", "lsquo": "‘", "rsquo": "’", "sbquo": "‚", "ldquo": "“", "rdquo": "”", "bdquo": "„",
        "lsaquo": "‹", "rsaquo": "›", "hellip": "…", "bull": "•", "trade": "™", "euro": "€",
    ]
    for (code, name) in zip(UInt8(0xA0)...UInt8.max, latin1) { characters[String(name)] = Character(Unicode.Scalar(code)) }
    return characters
}()
