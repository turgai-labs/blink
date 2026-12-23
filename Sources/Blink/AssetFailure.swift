/// Why a picture, a video, a sound or a typeface can't be made from what it's given. Each is made once, outside any
/// scene, and says there what's wrong.
public enum AssetFailure: Error, Hashable, CustomStringConvertible {
    /// A name with anything but what it can have in it.
    case name(String, allowed: String)
    /// A file, by its asset's name or its address, that isn't what it should be.
    case file(String, isNot: String)
    /// A picture or a video said to have no pixels.
    case noPixels(String)
    /// A video with no files.
    case noSources
    /// A file of a video whose picture isn't the size of its last one's.
    case size(String, last: String)
    /// A file of a video longer or shorter than its last one, by more than a tenth of a second.
    case length(String, last: String)

    public var description: String {
        switch self {
        case .name(let name, let allowed): "\"\(name)\" can't be its name, which is \(allowed)"
        case .file(let file, let kind): "\(file) isn't \(kind)"
        case .noPixels(let name): "\(name) is said to have no pixels"
        case .noSources: "a video has at least one source"
        case .size(let file, let last): "\(file) and \(last) aren't one video: their pictures aren't the same size"
        case .length(let file, let last): "\(file) and \(last) aren't one video: one is longer"
        }
    }
}

/// A name a page can name a file by: letters, digits, `-` and `_`.
func fileName(_ name: String) throws(AssetFailure) -> String {
    let isAllowed =
        !name.isEmpty
        && name.unicodeScalars.allSatisfy {
            $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0) || $0 == "-" || $0 == "_")
        }
    guard isAllowed else { throw .name(name, allowed: "letters, digits, - and _") }
    return name
}
