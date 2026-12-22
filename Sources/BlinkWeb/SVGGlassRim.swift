extension SVGRenderer.Drawing.Map {
    /// How a box's edge bends and is lit, drawn with gradients: in red and green how far in to read across and down, a
    /// half for none, over the displacement's scale; in blue the light, doubled. A few lines at any size, where pixels
    /// would be megabytes for a box that grows, as its rim, which doesn't grow with it, needs its own at every size.
    struct Rim {
        /// How far in it reads, over the displacement's scale, and its light, doubled, at depths from the edge in.
        private let depths: [(depth: Double, shift: Double, light: Double)]
        private let pieces: Pieces

        init(_ pieces: Pieces, optics: GlassOptics) {
            self.pieces = pieces
            // Where the measured bending and light turn, and a few between, as a narrow box's bending stops at its middle.
            let narrowing = min(1, pieces.inner / GlassOptics.narrowestBelow)
            let turns =
                GlassOptics.bendingProfile.map { $0.0 * narrowing } + optics.rimLightTable.map(\.0)
                + (0...8).map { pieces.inner * Double($0) / 8 }
            depths = Set(turns).filter { $0 <= pieces.depth }.sorted().map {
                ($0, optics.shift(depth: $0, inner: pieces.inner) / (2 * reach), 2 * optics.rimLight(depth: $0))
            }
        }

        /// A piece's picture as a data URL, in points, as it's drawn at the top left, mirrored to its own side.
        func picture(of piece: Piece) -> String {
            let (k, d) = (pieces.side, pieces.depth)
            return switch piece {
            case .topLeft: picture(k, corner(1, 1))
            case .topRight: picture(k, corner(-1, 1), flip: "matrix(-1 0 0 1 \(n(k)) 0)")
            case .bottomLeft: picture(k, corner(1, -1), flip: "matrix(1 0 0 -1 0 \(n(k)))")
            case .bottomRight: picture(k, corner(-1, -1), flip: "matrix(-1 0 0 -1 \(n(k)) \(n(k)))")
            // An edge is the same all along it, so it's stretched along itself.
            case .top: picture(d, top(1))
            case .bottom: picture(d, top(-1), flip: "matrix(1 0 0 -1 0 \(n(d)))")
            case .left: picture(d, left(1))
            case .right: picture(d, left(-1), flip: "matrix(-1 0 0 1 \(n(d)) 0)")
            }
        }

        /// A square picture. Its address holds no semicolon, which parts an animation's values.
        private func picture(_ side: Double, _ drawn: String, flip: String? = nil) -> String {
            let across = n(side * pixels)
            let svg =
                "<svg xmlns='http://www.w3.org/2000/svg' width='\(across)' height='\(across)' "
                + "viewBox='0 0 \(n(side)) \(n(side))' preserveAspectRatio='none'>"
                + (flip.map { "<g transform='\($0)'>\(drawn)</g>" } ?? drawn) + "</svg>"
            return "data:image/svg+xml,"
                + svg.replacing("%", with: "%25").replacing("#", with: "%23").replacing("<", with: "%3C")
                .replacing(">", with: "%3E")
        }

        /// The left edge, which reads across and has no light, all over; `side` is −1 where it's mirrored.
        private func left(_ side: Double) -> String {
            gradient("e", "x2='\(n(pieces.depth))' y2='0'", depths.map { ($0.depth, (0.5 + side * $0.shift, 0.5, 0)) })
                + "<path d='M0 0H\(n(pieces.side))V\(n(pieces.side))H0Z' fill='url(#e)'/>"
        }

        /// The top edge, which reads down and is lit, right of the diagonal, all over for an edge of its own.
        private func top(_ side: Double, corner: Bool = false) -> String {
            let k = n(pieces.side)
            return gradient(
                "t", "x2='0' y2='\(n(pieces.depth))'",
                depths.map { ($0.depth, (0.5, 0.5 + side * $0.shift, $0.light)) })
                + "<path d='M0 0H\(k)V\(k)\(corner ? "" : "H0")Z' fill='url(#t)'/>"
        }

        /// A corner: its edges, met along its diagonal, and its rounding over them.
        private func corner(_ x: Double, _ y: Double) -> String {
            let edges = pieces.side > pieces.corner ? left(x) + top(y, corner: true) : ""
            return edges + (pieces.corner > 0 ? round(x, y) : "")
        }

        /// A rounding, which reads towards its circle's middle: as far across as down as the way there goes, a slope
        /// across in red and one down in green, by how strongly it bends at that depth, which is the same all around:
        /// the flat grey covers as much of the slopes as it doesn't. Its light, by the square of how far up it
        /// faces, in blue, covered by black the same way.
        private func round(_ x: Double, _ y: Double) -> String {
            let r = pieces.corner
            let brightest = 1.25 * (depths.map(\.light).max() ?? 0)
            func share(_ value: Double, _ most: Double) -> Double { most > 0 ? min(1, value / most) : 0 }
            /// Around the middle, by how far from it: past the edge as at it.
            func cover(
                _ id: String, _ colour: String, _ strength: (_ shift: Double, _ light: Double, _ out: Double) -> Double
            )
                -> String
            {
                let outside = [1.45, 1.2, 1.1].map { ($0, depths[0].shift, depths[0].light) }
                let inside = depths.filter { $0.depth <= r }.map { (max(0.0001, 1 - $0.depth / r), $0.shift, $0.light) }
                let stops = (outside + inside).reversed().map { out, shift, light in
                    "<stop offset='\(n(out / 1.45))' stop-color='\(colour)' "
                        + "stop-opacity='\(n(1 - strength(shift, light, out)))'/>"
                }
                return "<radialGradient id='\(id)' gradientUnits='userSpaceOnUse' cx='\(n(r))' cy='\(n(r))' "
                    + "r='\(n(1.45 * r))'>\(stops.joined())</radialGradient>"
            }
            func square(_ fill: String, _ style: String = "") -> String {
                "<path d='M0 0H\(n(r))V\(n(r))H0Z' fill='\(fill)'\(style)/>"
            }
            let screen = " style='mix-blend-mode:screen'"
            let lit = (0...12).map { step in
                let up = 1 - Double(step) / 12
                return (r * Double(step) / 12, (0.0, 0.0, brightest * up * up))
            }
            return gradient("x", "x2='\(n(r))' y2='0'", [(0, (0.5 + x / 2, 0, 0)), (r, (0.5, 0, 0))])
                + gradient("y", "x2='0' y2='\(n(r))'", [(0, (0, 0.5 + y / 2, 0)), (r, (0, 0.5, 0))])
                + gradient("z", "x2='0' y2='\(n(r))'", lit)
                + cover("b", "rgb(128,128,0)") { shift, _, out in share(2 * shift / out, 1) }
                + cover("l", "rgb(0,0,0)") { _, light, out in share(light / (out * out), brightest) }
                + "<g>\(square("rgb(0,0,0)"))\(square("url(#x)"))\(square("url(#y)", screen))\(square("url(#b)"))"
                + "<g\(screen)>\(square("url(#z)"))\(square("url(#l)"))</g></g>"
        }

        /// A gradient from the picture's corner on, its colours at points along it.
        private func gradient(
            _ id: String, _ end: String, _ colours: [(at: Double, colour: (Double, Double, Double))]
        ) -> String {
            func byte(_ value: Double) -> Int { Int(max(0, min(255, (value * 255).rounded()))) }
            let length = max(0.0001, colours[colours.count - 1].at)
            let stops = colours.map { at, colour in
                "<stop offset='\(n(at / length))' "
                    + "stop-color='rgb(\(byte(colour.0)),\(byte(colour.1)),\(byte(colour.2)))'/>"
            }
            return "<linearGradient id='\(id)' gradientUnits='userSpaceOnUse' x1='0' y1='0' \(end)>\(stops.joined())"
                + "</linearGradient>"
        }

        private func n(_ value: Double) -> String { SVGRenderer.Format.number(value, decimals: 5) }
    }
}
