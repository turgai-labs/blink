/// The numbers WebGL 2's specification fixes, by their names there: what Blink draws glass with in a page.
enum GL {
    static let texture2D = Double(0x0DE1), texture0 = Double(0x84C0)
    static let minFilter = Double(0x2801), magFilter = Double(0x2800), wrapS = Double(0x2802), wrapT = Double(0x2803)
    static let linear = Double(0x2601), nearest = Double(0x2600), clampToEdge = Double(0x812F)
    static let rgba = Double(0x1908), rgba8 = Double(0x8058), unsignedByte = Double(0x1401)
    static let rgba16f = Double(0x881A), rg32f = Double(0x8230)
    static let unpackSkipRows = Double(0x0CF3), unpackSkipPixels = Double(0x0CF4)
    static let framebuffer = Double(0x8D40), colorAttachment0 = Double(0x8CE0)
    static let triangles = Double(0x0004), vertexShader = Double(0x8B31), fragmentShader = Double(0x8B30)
    static let compileStatus = Double(0x8B81), linkStatus = Double(0x8B82), colorBufferBit = Double(0x4000)
}
