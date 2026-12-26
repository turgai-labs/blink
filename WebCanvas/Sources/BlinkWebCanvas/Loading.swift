import Blink
import BlinkLayout
internal import JavaScriptEventLoop
import JavaScriptKit

/// Loading a scene's files in a page: done outside, and it takes time. Asked for through a token, in a scope around
/// what the page is given to load them from.
struct Loading: Outside {
    typealias Performer = PageFiles
}

/// What a page is given to load files from. A file given as bytes gets an address, which the page then has its
/// bytes under a second time until that's let go. It owns those addresses: dropped, every one still held is let go,
/// however the loading went.
struct PageFiles: ~Copyable {
    private var addresses: [String] = []

    init() {}

    deinit {
        let addresses = addresses
        logged { () throws(JSException) in
            for address in addresses { try PageURL.revokeObjectURL(address) }
        }
    }

    /// Something the page has started loading, which arrives or doesn't.
    struct Arriving {
        fileprivate let promise: JSObject
    }

    private mutating func address(of bytes: [UInt8], type: String) throws(JSException) -> String {
        let address = try PageURL.createObjectURL(Blob([JSTypedArray<UInt8>(bytes)], BlobOptions(type: type)))
        addresses.append(address)
        return address
    }

    fileprivate mutating func begin(_ typeface: Typeface) throws(JSException) -> Arriving {
        let address =
            switch typeface.source {
            case .file(.trueType, let bytes): try address(of: bytes, type: "font/ttf")
            case .file(.openType, let bytes): try address(of: bytes, type: "font/otf")
            case .url(let url): url.absoluteString
            }
        let face = try FontFace(typeface.name, "url(\"\(address)\")", FontFaceDescriptors(weight: "1 1000"))
        try pageDocument.fonts.add(face)
        return Arriving(promise: try face.load())
    }

    fileprivate mutating func begin(_ asset: ImageAsset) throws(JSException) -> (image: CanvasImage, arriving: Arriving)
    {
        let from: String
        switch asset.source {
        case .file(let bytes):
            let type =
                switch asset.format {
                case .png: "image/png"
                case .jpeg: "image/jpeg"
                case .webP: "image/webp"
                case .avif: "image/avif"
                }
            from = try address(of: bytes, type: type)
        case .url(let url): from = url.absoluteString
        }
        let image = try CanvasImage()
        try image.setSrc(from)
        return (image, Arriving(promise: try image.decode()))
    }

    fileprivate mutating func settle() throws(JSException) {
        for address in addresses { try PageURL.revokeObjectURL(address) }
        addresses = []
    }

    fileprivate static func arrived(_ arriving: Arriving) async -> Bool {
        do {
            _ = try await JSPromise(arriving.promise)?.value
            return true
        } catch {
            return false
        }
    }

    fileprivate static func bytes(of source: FileSource) async throws(JSException) -> [UInt8]? {
        switch source {
        case .file(let bytes): return bytes
        case .url(let url):
            guard let response = try await JSPromise(try fetchFile(url.absoluteString))?.value.object,
                response.ok.boolean == true,
                let read = try await JSPromise(from: response.bytes!())?.value,
                let bytes = JSTypedArray<UInt8>.construct(from: read)
            else { return nil }
            return bytes.withUnsafeBytes { Array($0) }
        }
    }
}

extension Token where Effect == Loading {
    /// Has the page start loading a typeface, registered under its name with every weight a variable file has.
    mutating func begin(_ typeface: Typeface) throws(JSException) -> PageFiles.Arriving {
        try performer.begin(typeface)
    }

    /// Has the page start loading and decoding a picture.
    mutating func begin(_ asset: ImageAsset) throws(JSException) -> (image: CanvasImage, arriving: PageFiles.Arriving) {
        try performer.begin(asset)
    }

    /// Whether what the page started loading came.
    func arrived(_ arriving: PageFiles.Arriving) async -> Bool {
        await PageFiles.arrived(arriving)
    }

    /// Everything begun has arrived or hasn't: the addresses made for files given as bytes are let go.
    mutating func settle() throws(JSException) { try performer.settle() }

    /// A file's bytes: what it was given, or what's at its URL, fetched by the page. None when there's no such file
    /// there; it throws when it can't be fetched.
    func bytes(of source: FileSource) async throws(JSException) -> [UInt8]? {
        try await PageFiles.bytes(of: source)
    }
}

/// Fetching a file: the page's `fetch`, which answers with a promise.
@JSFunction(jsName: "fetch", from: .global) func fetchFile(_ url: String) throws(JSException) -> JSObject
