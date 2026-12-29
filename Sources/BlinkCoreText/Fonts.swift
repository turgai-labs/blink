#if canImport(CoreText)
    @_exported public import BlinkLayout
    public import CoreText
    internal import Foundation
    internal import OSLog
    internal import Synchronization

    extension Measure {
        /// Text as Core Text lays it out to draw it: broken at each `\n`, and wrapped where Core Text's typesetter
        /// breaks a line that would be wider than the width given. Each line is as wide as Core Text draws it, kerning
        /// and ligatures included, without the spaces it broke at, and as high as a line of the font: ascent, descent
        /// and leading.
        public static var coreText: Measure {
            // The faces its lines' glyphs are in, by the name it gives them, to draw their outlines from.
            let faces = Faces()
            return Measure(
                { string, font, width in
                    let tracking = font.tracking * font.size.points
                    let font = faces.font(font)
                    let height = Distance(
                        clamping: CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font))
                    // Core Text sets a line's letters its ascent down from its top.
                    let baseline = Distance(clamping: CTFontGetAscent(font))
                    return string.split(separator: "\n", omittingEmptySubsequences: false).flatMap { paragraph in
                        lines(of: String(paragraph), in: font, tracking: tracking, width: width, faces: faces).map {
                            Line(
                                $0.string, size: Size(width: Distance(clamping: $0.width), height: height),
                                baseline: baseline, offsets: $0.offsets, glyphs: $0.glyphs, starts: $0.starts)
                        }
                    }
                },
                outline: { glyph in
                    guard let font = faces.fonts[glyph.face],
                        let path = CTFontCreatePathForGlyph(font, CGGlyph(glyph.id), nil)
                    else { return nil }
                    // Some faces build a letter of pieces that overlap, the system's too: joined, so its edge is the
                    // letter's, with no seams inside, and shorter for it. Any other is as its face draws it, from
                    // where that starts, as joining starts it elsewhere.
                    guard let drawn = Layer.Path(path), let joined = Layer.Path(path.normalized(using: .winding))
                    else { return nil }
                    return joined.length < drawn.length * 0.995 ? joined : drawn
                })
        }

        /// The faces a measure's glyphs are in, by name: its own, as the measure itself is a value.
        private final class Faces {
            var fonts: [String: CTFont] = [:]
            private var asked: [Font: CTFont] = [:]

            /// A font as Core Text draws it, made once.
            func font(_ font: Font) -> CTFont {
                if let made = asked[font] { return made }
                let made = font.coreText
                asked[font] = made
                return made
            }

            /// A face's name, the same for the same font at the same size and variation, kept to draw it from.
            func name(of font: CTFont) -> String {
                let variation = (CTFontCopyVariation(font) as? [NSNumber: NSNumber] ?? [:])
                    .sorted { $0.key.intValue < $1.key.intValue }.map { "\($0.key)=\($0.value)" }
                let name =
                    "\(CTFontCopyPostScriptName(font) as String) \(CTFontGetSize(font))"
                    + (variation.isEmpty ? "" : " " + variation.joined(separator: ","))
                if fonts[name] == nil { fonts[name] = font }
                return name
            }
        }

        /// A paragraph's lines, as Core Text's typesetter breaks them to fit a width; one line when there's none.
        private static func lines(
            of paragraph: String, in font: CTFont, tracking: Double, width: Distance?, faces: Faces
        ) -> [(
            string: String, width: Double, offsets: [Double], glyphs: [Glyph], starts: [Start]
        )] {
            let units = Array(paragraph.utf16)
            guard !units.isEmpty,
                let attributed = CFAttributedStringCreate(
                    nil, paragraph as CFString, Font.attributes(font, tracking: tracking))
            else { return [("", 0, [0], [], [Start(character: 0, at: 0)])] }
            let typesetter = CTTypesetterCreateWithAttributedString(attributed)
            var lines: [(string: String, width: Double, offsets: [Double], glyphs: [Glyph], starts: [Start])] = []
            var start = 0
            while start < units.count {
                let suggested = width.map { CTTypesetterSuggestLineBreak(typesetter, start, $0.points) } ?? units.count
                // A word wider than the width still takes a line of its own.
                let count = min(max(1, suggested), units.count - start)
                let line = CTTypesetterCreateLine(typesetter, CFRange(location: start, length: count))
                var string = String(decoding: units[start..<start + count], as: UTF16.self)
                while string.last?.isWhitespace == true { string.removeLast() }
                // The room is between its characters, none after the last: Core Text counts room added there as trailing
                // white space, but not room taken away.
                let width =
                    CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line)
                    - (string.isEmpty ? 0 : min(0, tracking))
                // Where Core Text sets each character, by where it starts among the line's UTF-16 units.
                var offsets = string.indices.map { index in
                    Double(
                        CTLineGetOffsetForStringIndex(
                            line, start + string.utf16.distance(from: string.startIndex, to: index), nil))
                }
                offsets.append(width)
                // Its glyphs, run by run, each in the face Core Text drew that run in: up from the baseline in Core
                // Text, down in Blink.
                var glyphs: [Glyph] = []
                // The UTF-16 units drawn as they are on their own, by one glyph, the one their face has for them; and
                // how far left what draws each unit starts.
                var alone = Set<Int>()
                var across: [Int: Double] = [:]
                var isRightToLeft = false
                for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
                    let count = CTRunGetGlyphCount(run)
                    // The face it's in, as Core Foundation types it: a font, checked, as its attributes are any.
                    guard count > 0, let attribute = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName],
                        CFGetTypeID(attribute as CFTypeRef) == CTFontGetTypeID(),
                        case let runFont = attribute as! CTFont
                    else { continue }
                    let face = faces.name(of: runFont)
                    var ids = [CGGlyph](repeating: 0, count: count)
                    var positions = [CGPoint](repeating: .zero, count: count)
                    CTRunGetGlyphs(run, CFRange(location: 0, length: count), &ids)
                    CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
                    if CTRunGetStatus(run).contains(.rightToLeft) { isRightToLeft = true }
                    var indices = [CFIndex](repeating: 0, count: count)
                    CTRunGetStringIndices(run, CFRange(location: 0, length: count), &indices)
                    for (index, position) in zip(indices, positions) {
                        across[index] = min(across[index] ?? .infinity, position.x)
                    }
                    let drawn = Dictionary(grouping: zip(indices, ids)) { $0.0 }
                    for (index, glyphs) in drawn where glyphs.count == 1 {
                        var own: CGGlyph = 0
                        if CTFontGetGlyphsForCharacters(runFont, [units[index]], &own, 1), own == glyphs[0].1 {
                            alone.insert(index)
                        }
                    }
                    for (id, position) in zip(ids, positions) {
                        glyphs.append(
                            Glyph(Glyph.Shape(face: face, id: Int(id)), at: Point(x: position.x, y: -position.y)))
                    }
                }
                // A character that's drawn as it is on its own starts apart from its neighbours.
                var (starts, unit, wasAlone) = ([Start(character: 0, at: 0)], start, false)
                for (place, character) in string.enumerated() {
                    let isAlone = character.utf16.count == 1 && alone.contains(unit)
                    if place > 0, !isRightToLeft, isAlone || wasAlone, let across = across[unit] {
                        starts.append(Start(character: place, at: across))
                    }
                    (unit, wasAlone) = (unit + character.utf16.count, isAlone)
                }
                lines.append((string, width, offsets, glyphs, starts))
                start += count
            }
            return lines
        }
    }

    extension Layer.Path {
        /// A Core Graphics path, up positive, as Blink's, down positive; none drawn, none.
        init?(_ path: CGPath) {
            var start: Point?
            var segments: [Segment] = []
            path.applyWithBlock { element in
                let points = element.pointee.points
                func point(_ index: Int) -> Point { Point(x: points[index].x, y: -points[index].y) }
                switch element.pointee.type {
                case .moveToPoint:
                    if start == nil { start = point(0) } else { segments.append(.move(to: point(0))) }
                case .addLineToPoint: segments.append(.line(to: point(0)))
                case .addQuadCurveToPoint: segments.append(.quadratic(control: point(0), to: point(1)))
                case .addCurveToPoint:
                    segments.append(.cubic(control1: point(0), control2: point(1), to: point(2)))
                case .closeSubpath: segments.append(.close)
                @unknown default: break
                }
            }
            guard let start, !segments.isEmpty else { return nil }
            self.init(start: start, segments: segments)
        }
    }

    extension Font {
        /// How Core Text sets text in a font with so many points of room added between its characters: as the typeface
        /// has it when there's none, with its own ligatures and kerning.
        public static func attributes(_ font: CTFont, tracking: Double) -> CFDictionary {
            tracking == 0
                ? [kCTFontAttributeName: font] as CFDictionary
                : [kCTFontAttributeName: font, kCTTrackingAttributeName: tracking as CFNumber] as CFDictionary
        }

        /// The font as Core Text draws it: what video and SwiftUI draw with, and what measures text.
        public var coreText: CTFont {
            switch face {
            case .system:
                let base =
                    CTFontCreateUIFontForLanguage(.system, size.points, nil)
                    ?? CTFontCreateWithName("Helvetica" as CFString, size.points, nil)
                let traits = [kCTFontWeightTrait: Self.weightTrait(weight)] as CFDictionary
                let descriptor = CTFontDescriptorCreateCopyWithAttributes(
                    CTFontCopyFontDescriptor(base), [kCTFontTraitsAttribute: traits] as CFDictionary)
                return CTFontCreateWithFontDescriptor(descriptor, size.points, nil)
            case .typeface(let typeface):
                // A file Core Text can't read draws in the system typeface rather than not at all.
                guard let graphics = Typefaces.graphicsFont(typeface) else {
                    return Font.system(size: size, weight: weight).coreText
                }
                let base = CTFontCreateWithGraphicsFont(graphics, size.points, nil, nil)
                // A variable typeface draws the weight asked for; one that isn't keeps its own.
                guard CTFontCopyVariationAxes(base) != nil else { return base }
                let weightAxis = 0x7767_6874  // 'wght'
                let variation = [kCTFontVariationAttribute: [weightAxis: weight.value]] as CFDictionary
                return CTFontCreateCopyWithAttributes(
                    base, size.points, nil, CTFontDescriptorCreateWithAttributes(variation))
            }
        }

        /// The system typeface's weight trait for a weight, which Core Text scales from -1 to 1.
        private static func weightTrait(_ weight: Weight) -> Double {
            let marks: [(weight: Double, trait: Double)] = [
                (1, -1), (100, -0.8), (200, -0.6), (300, -0.4), (400, 0), (500, 0.23), (600, 0.3), (700, 0.4),
                (800, 0.56), (900, 0.62), (1000, 0.7),
            ]
            let value = weight.value
            guard let upper = marks.firstIndex(where: { $0.weight >= value }), upper > 0 else { return marks[0].trait }
            let (a, b) = (marks[upper - 1], marks[upper])
            return a.trait + (b.trait - a.trait) * (value - a.weight) / (b.weight - a.weight)
        }
    }

    /// Core Text's own reading of each typeface's file, made once for the whole process: SwiftUI asks for its font every
    /// frame, and every renderer and layout draws with the same ones. Blink's one piece of shared state, behind a mutex.
    enum Typefaces {
        /// What identifies a typeface, as the cache keeps it: only values that are safe to share. Found by its name, as
        /// hashing a whole file each time costs more than laying out the text; its file is compared when names match.
        private struct Key: Hashable {
            enum File: Hashable {
                case bytes([UInt8])
                case url(URL)
            }
            let name: String
            let file: File

            func hash(into hasher: inout Hasher) { hasher.combine(name) }
        }

        private static let loaded = Mutex<[Key: CGFont]>([:])

        /// The typeface as Core Text reads it, from its file or the file at its URL, read once; none when that can't be read
        /// or begins like a font but isn't one Core Text can read, which is logged.
        static func graphicsFont(_ typeface: Typeface) -> CGFont? {
            let file: Key.File =
                switch typeface.source {
                case .file(_, let bytes): .bytes(bytes)
                case .url(let url): .url(url)
                }
            let key = Key(name: typeface.name, file: file)
            return loaded.withLock { fonts in
                if let font = fonts[key] { return font }
                let bytes: [UInt8]
                switch key.file {
                case .bytes(let file): bytes = file
                case .url(let url):
                    do {
                        bytes = try Files.bytes(at: url)
                    } catch {
                        Logger(subsystem: "Blink", category: "typefaces").error(
                            "\(key.name) couldn't be read from \(url.absoluteString): \(error)")
                        return nil
                    }
                }
                guard let font = CGDataProvider(data: Data(bytes) as CFData).flatMap(CGFont.init) else { return nil }
                fonts[key] = font
                return font
            }
        }
    }
#endif
