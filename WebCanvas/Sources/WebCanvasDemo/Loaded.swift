import Blink

/// What a page's files make, or a stop that says why they don't.
func loaded<Asset>(_ load: () throws(AssetFailure) -> Asset) -> Asset {
    do { return try load() } catch { preconditionFailure(error.description) }
}

/// A file's address, as the page gives it.
func address(_ text: String) -> URL {
    guard let url = URL(string: text) else { preconditionFailure("\(text) isn't an address") }
    return url
}
