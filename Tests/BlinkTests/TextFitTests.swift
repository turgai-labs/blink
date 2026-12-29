import Blink
import Testing

@_spi(Reading) @testable import BlinkLayout

/// Text says how many lines it may have and how small it may be set to fit, as SwiftUI's does. In the tests' engine a
/// character is half its font's size wide: "Strength" at 40 is 160.
struct TextFitTests {
    static func texts(@ElementBuilder _ elements: () -> Elements) -> [Picture.Text] {
        let scene = Scene(size: Size(width: 400, height: 300), length: .seconds(1), elements)
        return Composition(scene, measure: Self.measure).picture(at: .start).everyItem.compactMap {
            if case .text(let text) = $0 { text } else { nil }
        }
    }
    /// An engine whose characters are half their font's size wide, and whose lines are as high as it: words wrap
    /// where a line would be wider than it's given.
    static var measure: Measure {
        Measure { string, font, width in
            let wide = font.size.points / 2
            let lines = string.split(separator: " ").map(String.init).reduce(into: [String]()) { lines, word in
                if let last = lines.last, let width, Double(last.count + 1 + word.count) * wide <= width.points {
                    lines[lines.count - 1] = last + " " + word
                } else if let last = lines.last, width == nil {
                    lines[lines.count - 1] = last + " " + word
                } else {
                    lines.append(word)
                }
            }
            return (lines.isEmpty ? [""] : lines).map {
                Measure.Line(
                    $0, size: Size(width: Distance(clamping: Double($0.count) * wide), height: font.size),
                    baseline: Distance(clamping: font.size.points * 0.75), offsets: (0...$0.count).map { Double($0) * wide })
            }
        }
    }
    static var word: Text { Text("Strength").font(.system(size: 40)) }

    @Test func textThatFitsIsItsOwnSize() {
        let fits = Self.texts { Self.word.lineLimit(1).minimumScaleFactor(0.5).frame(width: 200) }
        #expect(fits.map(\.font.size.points) == [40])
    }

    /// Too wide for what it's offered, it's set as little smaller as fits: 120 wide is three quarters of its size.
    @Test func textIsSetSmallerToFit() throws {
        let fitted = try #require(Self.texts { Self.word.lineLimit(1).minimumScaleFactor(0.5).frame(width: 120) }.first)
        #expect(abs(fitted.font.size.points - 30) <= 0.4 && fitted.font.size.points <= 30)
        #expect(fitted.size.width.points <= 120)
    }

    /// It's never smaller than it may be, even where that doesn't fit.
    @Test func textIsNeverSmallerThanItMayBe() {
        let small = Self.texts { Self.word.lineLimit(1).minimumScaleFactor(0.9).frame(width: 80) }
        #expect(small.map(\.font.size.points) == [36])
    }

    /// Without leave to be smaller it's its own size, and only what's past its last line isn't set.
    @Test func whatIsPastTheLastLineIsNotSet() {
        let two = Self.texts { Text("one two three").font(.system(size: 40)).frame(width: 70) }
        #expect(two.map(\.string) == ["one", "two", "three"])
        let limited = Self.texts { Text("one two three").font(.system(size: 40)).lineLimit(2).frame(width: 70) }
        #expect(limited.map(\.string) == ["one", "two"])
        #expect(limited.map(\.font.size.points) == [40, 40])
    }

    /// Three words in two lines: set smaller until two of them share a line.
    @Test func textIsSetSmallerToFitItsLines() {
        let fitted = Self.texts {
            Text("one two three").font(.system(size: 40)).lineLimit(2).minimumScaleFactor(0.25).frame(width: 120)
        }
        #expect(fitted.map(\.string) == ["one two", "three"])
        #expect(fitted.allSatisfy { $0.font.size.points < 40 && $0.size.width.points <= 120 })
    }
}
