#if os(macOS)
    import Blink
    import BlinkCoreText
    import BlinkLayout
    import CoreGraphics
    import CoreText
    import Foundation
    import Testing

    @testable import BlinkWeb

    /// A drawing that carries a typeface carries only the glyphs its text is set with: the rest of the file is most of
    /// what's sent, and what a browser holds.
    struct TypefaceCutTests {
        /// The typeface the tests cut: Geist, every weight in one file.
        private static func whole() throws -> [UInt8] {
            let repository = (0..<3).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
            return [UInt8](try Data(contentsOf: repository.appending(path: "Fonts/Geist/Geist[wght].ttf")))
        }

        /// A font Core Text makes of a file's bytes, at a weight.
        private static func font(_ bytes: [UInt8], weight: Double) throws -> CTFont {
            let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
            let base = CTFontCreateWithGraphicsFont(try #require(CGFont(provider)), 100, nil, nil)
            let varied = CTFontDescriptorCreateCopyWithVariation(
                CTFontCopyFontDescriptor(base), 0x7767_6874 as CFNumber, weight)
            return CTFontCreateWithFontDescriptor(varied, 100, nil)
        }

        private static func glyph(_ character: Character, in font: CTFont) -> CGGlyph {
            var (units, glyphs) = (Array(String(character).utf16), [CGGlyph](repeating: 0, count: 1))
            CTFontGetGlyphsForCharacters(font, &units, &glyphs, 1)
            return glyphs[0]
        }

        @Test func aKeptGlyphIsDrawnAndSetAsItWasAtEveryWeight() throws {
            let file = try Self.whole()
            let cut = try #require(TypefaceCut(file))
            let kept = try #require(cut.glyph(for: "k"))
            let made = cut.keeping([kept], plain: true)
            for weight in [100.0, 400, 900] {
                let (whole, small) = (try Self.font(file, weight: weight), try Self.font(made, weight: weight))
                let glyph = Self.glyph("k", in: whole)
                #expect(Int(glyph) == kept)
                #expect(Self.glyph("k", in: small) == glyph)
                let before = try #require(CTFontCreatePathForGlyph(whole, glyph, nil))
                let after = try #require(CTFontCreatePathForGlyph(small, glyph, nil))
                #expect(before.boundingBox == after.boundingBox)
                var (one, same) = ([glyph], [glyph])
                #expect(
                    CTFontGetAdvancesForGlyphs(whole, .horizontal, &one, nil, 1)
                        == CTFontGetAdvancesForGlyphs(small, .horizontal, &same, nil, 1))
            }
        }

        @Test func aGlyphThatIsntKeptHasNoOutlineButItsNumberAndItsWidth() throws {
            let file = try Self.whole()
            let cut = try #require(TypefaceCut(file))
            let made = cut.keeping([try #require(cut.glyph(for: "k"))], plain: true)
            let (whole, small) = (try Self.font(file, weight: 700), try Self.font(made, weight: 700))
            let glyph = Self.glyph("m", in: whole)
            #expect(Self.glyph("m", in: small) == glyph)
            #expect(CTFontCreatePathForGlyph(small, glyph, nil) == nil)
            var (one, same) = ([glyph], [glyph])
            #expect(
                CTFontGetAdvancesForGlyphs(whole, .horizontal, &one, nil, 1)
                    == CTFontGetAdvancesForGlyphs(small, .horizontal, &same, nil, 1))
            #expect(CTFontGetGlyphCount(small) == CTFontGetGlyphCount(whole))
        }

        @Test func aGlyphMadeOfOthersKeepsThem() throws {
            let file = try Self.whole()
            let cut = try #require(TypefaceCut(file))
            let made = cut.keeping([try #require(cut.glyph(for: "é"))], plain: true)
            let (whole, small) = (try Self.font(file, weight: 400), try Self.font(made, weight: 400))
            let glyph = Self.glyph("é", in: whole)
            let before = try #require(CTFontCreatePathForGlyph(whole, glyph, nil))
            let after = try #require(CTFontCreatePathForGlyph(small, glyph, nil))
            #expect(before.boundingBox == after.boundingBox)
        }

        @Test func itsAFractionOfTheFile() throws {
            let file = try Self.whole()
            let cut = try #require(TypefaceCut(file))
            let letters = Set("make your own".unicodeScalars.compactMap { cut.glyph(for: $0) })
            #expect(cut.keeping(letters, plain: true).count < file.count / 5)
            // What joins and kerns glyphs is kept for text that isn't set a character at a time.
            #expect(cut.keeping(letters, plain: false).count > cut.keeping(letters, plain: true).count)
        }

        @Test func whatIsntATrueTypeFileIsLeftAlone() {
            #expect(TypefaceCut([0x4F, 0x54, 0x54, 0x4F] + [UInt8](repeating: 0, count: 64)) == nil)
            #expect(TypefaceCut([1, 2, 3]) == nil)
        }

        /// The typeface a drawing carries, as it's written into it.
        private static func embedded(in drawing: String) throws -> [UInt8] {
            let found = try #require(drawing.firstMatch(of: /font\/ttf;base64,([A-Za-z0-9+\/=]+)/))
            return [UInt8](try #require(Data(base64Encoded: String(found.output.1))))
        }

        @Test func aDrawingCarriesOnlyItsOwnLetters() throws {
            let file = try Self.whole()
            let typeface = try Typeface(name: "Geist", bytes: file)
            let scene = Scene(size: Size(width: 600, height: 200), length: .seconds(1)) {
                Text("look").font(.custom(typeface, size: 80).weight(.black))
            }
            let drawing = SVGRenderer.drawing(of: Composition(scene, measure: .coreText))
            let carried = try Self.embedded(in: drawing)
            #expect(carried.count < file.count / 5)
            let small = try Self.font(carried, weight: 900)
            for letter in "lok" { #expect(CTFontCreatePathForGlyph(small, Self.glyph(letter, in: small), nil) != nil) }
            #expect(CTFontCreatePathForGlyph(small, Self.glyph("z", in: small), nil) == nil)
        }

        @Test func aDrawingWhoseGlyphsArentKnownCarriesTheWholeFile() throws {
            let file = try Self.whole()
            let typeface = try Typeface(name: "Geist", bytes: file)
            let scene = Scene(size: Size(width: 600, height: 200), length: .seconds(1)) {
                Text("look").font(.custom(typeface, size: 80))
            }
            // A measure that says how big text is, and not which glyphs draw it.
            let drawing = SVGRenderer.drawing(of: Composition(scene, measure: CompositionTests.measure))
            #expect(try Self.embedded(in: drawing) == file)
        }
    }
#endif
