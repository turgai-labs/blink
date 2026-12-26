import JavaScriptKit

/// The browser's video decoder: compressed samples in, frames out through a callback, in the order they show.
@JSClass(from: .global) struct VideoDecoder {
    /// A decoder calling `output` with each frame and `error` when it fails, both properties of the object given.
    @JSFunction init(_ callbacks: JSObject) throws(JSException)
    @JSFunction func configure(_ configuration: VideoDecoderConfiguration) throws(JSException)
    @JSFunction func decode(_ chunk: EncodedVideoChunk) throws(JSException)
    /// Drops everything waiting to be decoded; it has to be configured again.
    @JSFunction func reset() throws(JSException)
    /// Has it finish every sample given: the frames it held back for what might follow come out.
    @JSFunction func flush() throws(JSException)
    /// Ends it for good, with all it holds.
    @JSFunction func close() throws(JSException)
}

/// Setting an object's properties, for those BridgeJS can't write as a struct's: functions.
@JSClass(jsName: "Reflect", from: .global) struct ObjectProperties {
    @JSFunction(jsName: "set") static func setFrames(
        _ object: JSObject, _ name: String, _ function: JSTypedClosure<(VideoFrame) -> Void>
    ) throws(JSException) -> Bool
    /// Whether an object has a property, its own or one it inherits.
    @JSFunction static func has(_ object: JSObject, _ name: String) throws(JSException) -> Bool
    @JSFunction(jsName: "set") static func setErrors(
        _ object: JSObject, _ name: String, _ function: JSTypedClosure<(JSObject) -> Void>
    ) throws(JSException) -> Bool
}

@JS struct VideoDecoderConfiguration {
    /// The codec's name as pages write it, such as `avc1.640020`.
    var codec: String
    /// What the decoder is set up with: the file's own record.
    var description: JSTypedArray<UInt8>
    var optimizeForLatency: Bool
}

/// A compressed sample as the decoder takes one.
@JSClass(from: .global) struct EncodedVideoChunk {
    @JSFunction init(_ sample: EncodedVideoChunkSample) throws(JSException)
}

@JS struct EncodedVideoChunkSample {
    /// `key` for one that decodes on its own, `delta` otherwise.
    var type: String
    /// When it shows, in microseconds: the frame decoded from it carries the same.
    var timestamp: Double
    var data: JSTypedArray<UInt8>
}

/// A decoded frame, which holds the decoder's memory until it's closed.
@JSClass struct VideoFrame {
    @JSGetter var timestamp: Double
    @JSFunction func close() throws(JSException)
}

/// The page's console, where what goes wrong is logged.
@JSClass struct PageConsole {
    @JSFunction func error(_ message: String) throws(JSException)
}

@JSGetter(jsName: "console", from: .global) var pageConsole: PageConsole

/// Does what lets go of something, where there's nobody to throw to: what goes wrong is logged.
func logged(_ work: () throws(JSException) -> Void) {
    do {
        try work()
    } catch {
        do {
            try pageConsole.error("Blink: something couldn't be let go of: \(error.description)")
        } catch {
            // Nothing more to tell it with.
        }
    }
}
