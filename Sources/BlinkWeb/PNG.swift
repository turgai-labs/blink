extension SVGRenderer {
    /// Pictures as PNG files, as a drawing embeds what it makes of its own: 8-bit RGB, stored without compression, in
    /// the standard library only, so it's written the same on every platform.
    enum PNG {
        /// A picture's file, from its pixels' red, green and blue, row by row from the top left.
        static func file(width: Int, height: Int, rgb: [UInt8]) -> [UInt8] {
            precondition(rgb.count == width * height * 3, "a PNG's pixels are three bytes each")
            var header: [UInt8] = []
            header += bigEndian(UInt32(width)) + bigEndian(UInt32(height))
            header += [8, 2, 0, 0, 0]  // 8 bits a channel, RGB, deflate, no filter, no interlace
            // Each row after a byte saying it isn't filtered.
            var rows: [UInt8] = []
            rows.reserveCapacity(height * (width * 3 + 1))
            for row in 0..<height {
                rows.append(0)
                rows += rgb[(row * width * 3)..<((row + 1) * width * 3)]
            }
            return [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] + chunk("IHDR", header)
                + chunk("IDAT", zlib(rows)) + chunk("IEND", [])
        }

        /// Bytes in a zlib stream of stored deflate blocks, at most 65,535 bytes each.
        private static func zlib(_ bytes: [UInt8]) -> [UInt8] {
            var out: [UInt8] = [0x78, 0x01]
            var start = 0
            repeat {
                let end = min(start + 65_535, bytes.count)
                let length = UInt16(end - start)
                out.append(end == bytes.count ? 1 : 0)
                out += [UInt8(length & 0xFF), UInt8(length >> 8), UInt8(~length & 0xFF), UInt8(~length >> 8)]
                out += bytes[start..<end]
                start = end
            } while start < bytes.count
            var (a, b): (UInt32, UInt32) = (1, 0)
            for byte in bytes {
                a = (a + UInt32(byte)) % 65_521
                b = (b + a) % 65_521
            }
            return out + bigEndian(b << 16 | a)
        }

        private static func chunk(_ type: String, _ data: [UInt8]) -> [UInt8] {
            let named = Array(type.utf8) + data
            return bigEndian(UInt32(data.count)) + named + bigEndian(crc(named))
        }

        private static func crc(_ bytes: [UInt8]) -> UInt32 {
            var crc: UInt32 = 0xFFFF_FFFF
            for byte in bytes {
                crc ^= UInt32(byte)
                for _ in 0..<8 { crc = crc & 1 == 1 ? 0xEDB8_8320 ^ (crc >> 1) : crc >> 1 }
            }
            return ~crc
        }

        private static func bigEndian(_ value: UInt32) -> [UInt8] {
            [UInt8(value >> 24), UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)]
        }
    }
}
