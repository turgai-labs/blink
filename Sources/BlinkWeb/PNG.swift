extension SVGRenderer {
    /// Pictures as PNG files, as a drawing embeds what it makes of its own: 8 bits a channel, each row filtered as PNG
    /// does and the whole deflated with runs of repeated bytes, which a map's flat parts are, in the standard library
    /// only, so it's written the same on every platform.
    enum PNG {
        /// A picture's file, from its pixels' channels, row by row from the top left: three a pixel, red, green and
        /// blue; or four, with opacity, not multiplied in.
        static func file(width: Int, height: Int, channels: Int = 3, pixels: [UInt8]) -> [UInt8] {
            precondition(channels == 3 || channels == 4, "a PNG here is RGB or RGBA")
            precondition(pixels.count == width * height * channels, "a picture has every pixel's channels")
            var header: [UInt8] = []
            header += bigEndian(UInt32(width)) + bigEndian(UInt32(height))
            header += [8, channels == 4 ? 6 : 2, 0, 0, 0]  // 8 bits, RGB(A), deflate, adaptive filters, no interlace
            let stride = width * channels
            let pixels = pixels.span
            var rows = UniqueArray<UInt8>(repeating: 0, count: height * (stride + 1))
            var sub = UniqueArray<UInt8>(repeating: 0, count: stride)
            var up = UniqueArray<UInt8>(repeating: 0, count: stride)
            for row in 0..<height {
                let start = row * stride
                // Each byte less the one a pixel before it, or the one above it: whichever leaves less, as flat
                // stretches then become runs of zeros.
                let line = pixels.extracting(start..<start + stride)
                for index in 0..<stride { sub[index] = line[index] &- (index >= channels ? line[index - channels] : 0) }
                if row > 0 {
                    let above = pixels.extracting(start - stride..<start)
                    for index in 0..<stride { up[index] = line[index] &- above[index] }
                }
                let useUp = row > 0 && cost(up.span) < cost(sub.span)
                let at = row * (stride + 1)
                rows[at] = useUp ? 2 : 1
                for index in 0..<stride { rows[at + 1 + index] = useUp ? up[index] : sub[index] }
            }
            return [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] + chunk("IHDR", header)
                + chunk("IDAT", zlib(rows.span)) + chunk("IEND", [])
        }

        /// How much a filtered row leaves: each byte by how far it is from none, either way.
        private static func cost(_ row: Span<UInt8>) -> Int {
            var cost = 0
            for index in row.indices { cost += Int(min(row[index], 0 &- row[index])) }
            return cost
        }

        /// Bytes as a zlib stream: one deflate block in its fixed codes, each run of a byte repeating the one before
        /// it written as a match one back.
        private static func zlib(_ bytes: Span<UInt8>) -> [UInt8] {
            let (codes, lengths, bases, extras) = (Self.codes, Self.lengths, Self.bases, Self.extras)
            var out: [UInt8] = [0x78, 0x01]
            out.reserveCapacity(bytes.count / 4 + 16)
            // Bits gathered in a word, the first in its lowest, written out a byte at a time.
            var (held, count): (UInt64, Int) = (0, 0)
            func flush() {
                while count >= 8 {
                    out.append(UInt8(truncatingIfNeeded: held))
                    held >>= 8
                    count -= 8
                }
            }
            held |= 0b011  // the last block, in the fixed codes
            count = 3
            var index = 0
            while index < bytes.count {
                var run = 0
                if index > 0 {
                    let last = bytes[index - 1]
                    while index + run < bytes.count, run < 258, bytes[index + run] == last { run += 1 }
                }
                if run >= 3 {
                    var slot = bases.count - 1
                    while bases[slot] > run { slot -= 1 }
                    let symbol = 257 + slot
                    held |= UInt64(codes[symbol]) << UInt64(count)
                    count += Int(lengths[symbol])
                    held |= UInt64(run - bases[slot]) << UInt64(count)
                    count += extras[slot]
                    count += 5  // distance code 0, one back: five zero bits
                    flush()
                    index += run
                } else {
                    let symbol = Int(bytes[index])
                    held |= UInt64(codes[symbol]) << UInt64(count)
                    count += Int(lengths[symbol])
                    flush()
                    index += 1
                }
            }
            held |= UInt64(codes[256]) << UInt64(count)  // the block's end
            count += Int(lengths[256])
            flush()
            if count > 0 { out.append(UInt8(truncatingIfNeeded: held)) }
            var (a, b): (UInt32, UInt32) = (1, 0)
            // As many at once as add up within 32 bits.
            for start in Swift.stride(from: 0, to: bytes.count, by: 5552) {
                for index in start..<min(bytes.count, start + 5552) {
                    a += UInt32(bytes[index])
                    b += a
                }
                (a, b) = (a % 65_521, b % 65_521)
            }
            return out + bigEndian(b << 16 | a)
        }

        /// Each literal or length symbol's fixed code, its bits reversed to be written lowest first, and how long.
        private static let (codes, lengths): ([UInt32], [UInt8]) = {
            var (codes, lengths) = ([UInt32](), [UInt8]())
            for symbol in 0..<288 {
                let (code, length): (Int, Int) =
                    switch symbol {
                    case 0...143: (0x30 + symbol, 8)
                    case 144...255: (0x190 + symbol - 144, 9)
                    case 256...279: (symbol - 256, 7)
                    default: (0xC0 + symbol - 280, 8)
                    }
                var reversed = 0
                for bit in 0..<length { reversed |= ((code >> bit) & 1) << (length - 1 - bit) }
                codes.append(UInt32(reversed))
                lengths.append(UInt8(length))
            }
            return (codes, lengths)
        }()
        /// Where each length symbol's lengths start, and how many extra bits say which.
        private static let bases = [
            3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195,
            227,
            258,
        ]
        private static let extras = [
            0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0,
        ]

        private static func chunk(_ type: String, _ data: [UInt8]) -> [UInt8] {
            let named = Array(type.utf8) + data
            return bigEndian(UInt32(data.count)) + named + bigEndian(crc(named))
        }

        private static func crc(_ bytes: [UInt8]) -> UInt32 {
            var crc: UInt32 = 0xFFFF_FFFF
            for byte in bytes { crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
            return ~crc
        }

        /// The CRC of each byte, as PNG's checks are worked out a byte at a time.
        private static let crcTable: [UInt32] = (0..<256).map { index in
            var crc = UInt32(index)
            for _ in 0..<8 { crc = crc & 1 == 1 ? 0xEDB8_8320 ^ (crc >> 1) : crc >> 1 }
            return crc
        }

        private static func bigEndian(_ value: UInt32) -> [UInt8] {
            [UInt8(value >> 24), UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)]
        }
    }
}
