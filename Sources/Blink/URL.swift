// Where a file is: a URL. Where Foundation exists, it's Foundation's own, with its files, bases and schemes. Embedded
// Swift has no Foundation, and there a URL is the string a page is given, which the browser resolves as it does any.
#if canImport(Foundation)
    public import struct Foundation.URL

    public typealias URL = Foundation.URL
#else
    /// A URL as a page writes one, whole or relative to the page: Foundation's, as far as Blink reads one.
    public struct URL: Hashable {
        public let absoluteString: String

        /// A URL, if a page could write it: not empty, with no spaces, quotes, backslashes or angle brackets.
        public init?(string: String) {
            guard !string.isEmpty, !string.contains(where: { $0.isWhitespace || "\"'\\<>".contains($0) }) else {
                return nil
            }
            absoluteString = string
        }
    }
#endif

/// Where a picture's or a video's file is, as Rive's assets are embedded or referenced and Lottie's are a data URL or
/// a path: the file itself, which every output can draw from, or its URL.
public enum FileSource: Hashable {
    case file(bytes: [UInt8])
    /// Kept apart, as how big Foundation's is is only known as it runs: held in place, everything that could have a
    /// picture, down to a plain colour, would be as slow to copy.
    indirect case url(URL)
}

/// Whether a name is one a page can name a file by: letters, digits, `-` and `_`.
func namesAFile(_ name: String) -> Bool {
    !name.isEmpty
        && name.unicodeScalars.allSatisfy {
            $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0) || $0 == "-" || $0 == "_")
        }
}
