/// Text measured in one place and laid out in another: a measure that writes down every question layout asks it and
/// the answer, and a measure that answers from what was written down. A page's text is measured by Core Text where
/// the page is built, and laid out from that record in the browser, which has no Core Text.
extension Measure {
    /// What layout asked of a measure, and what it answered.
    public struct Answer {
        public let string: String
        /// The typeface's name; none for the system's.
        public let typeface: String?
        public let size: Distance
        public let weight: Font.Weight
        /// The width the lines had to fit; none when they had all the room.
        public let width: Distance?
        public let lines: [Line]

        public init(
            string: String, typeface: String?, size: Distance, weight: Font.Weight, width: Distance?, lines: [Line]
        ) {
            (self.string, self.typeface, self.size, self.weight, self.width, self.lines) = (
                string, typeface, size, weight, width, lines
            )
        }

        fileprivate func answers(_ string: String, _ font: Font, _ width: Distance?) -> Bool {
            self.string == string && typeface == font.typefaceName && size == font.size && weight == font.weight
                && self.width == width
        }
    }

    /// Where a recording measure writes: a place of its own, as the measure itself is a value.
    public final class Record {
        public private(set) var answers: [Answer] = []

        public init() {}

        fileprivate func add(_ answer: Answer) { answers.append(answer) }
    }

    /// This measure, writing each new question and its answer into a record.
    public func recording(into record: Record) -> Measure {
        Measure { string, font, width in
            let lines = lines(string, font, width)
            if !record.answers.contains(where: { $0.answers(string, font, width) }) {
                record.add(
                    Answer(
                        string: string, typeface: font.typefaceName, size: font.size, weight: font.weight, width: width,
                        lines: lines))
            }
            return lines
        }
    }

    /// A measure that answers only what was recorded: the same layout asks the same questions. A question that
    /// wasn't recorded stops the program, as its text can't be laid out.
    public static func replaying(_ answers: [Answer]) -> Measure {
        Measure { string, font, width in
            guard let answer = answers.first(where: { $0.answers(string, font, width) }) else {
                preconditionFailure("no measure was recorded for this text")
            }
            return answer.lines
        }
    }
}

extension Font {
    /// The name of its typeface; none for the system's.
    public var typefaceName: String? {
        switch face {
        case .system: nil
        case .typeface(let typeface): typeface.name
        }
    }
}
