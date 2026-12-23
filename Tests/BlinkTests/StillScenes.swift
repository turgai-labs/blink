#if canImport(AVFoundation)
    import Blink
    import Foundation

    /// A small scene for each thing Blink draws, and the moment of it that's kept as a still.
    enum StillScene: String, CaseIterable {
        case text, writing, gradients, shapes, lines, masks, effects, glass, movingGlass, matched

        static var blue: Color { Color(sRGB: 0x2864e8) }
        static var light: Color { Color(sRGB: 0x9fd0ff) }
        static var pink: Color { Color(sRGB: 0xf2708f) }
        static var across: LinearGradient { .linearGradient([light, pink], from: .leading, to: .trailing) }
        static var down: LinearGradient { .linearGradient([light, blue], from: .top, to: .bottom) }
        static var star: Path {
            Path("M50 5L61 39L97 39L68 60L79 95L50 74L21 95L32 60L3 39L39 39Z", in: Size(width: 100, height: 100))
        }

        var moment: Moment { .milliseconds(700) }

        func scene(typeface: Typeface, picture: ImageAsset) -> Scene {
            func text(_ string: String, _ size: Distance) -> Text {
                Text(string).font(.custom(typeface, size: size).weight(.bold)).color(.white)
            }
            func scene(@ElementBuilder _ elements: () -> Elements) -> Scene {
                Scene(
                    size: Size(width: 480, height: 270), length: .seconds(2), background: Color(sRGB: 0x173040),
                    elements)
            }
            return switch self {
            // Kerning, ligatures, and an outline that has to lie on its letters.
            case .text:
                scene {
                    text("make your own", 54).at(Point(x: 240, y: 60))
                    text("make your own", 54).stroke(Self.pink, width: 2).at(Point(x: 240, y: 60))
                    text("AV To office ->", 44).at(Point(x: 240, y: 140))
                    text("turned and small", 24).rotation(.degrees(-8)).opacity(0.6).at(Point(x: 240, y: 215))
                }
            // Emoji, and scripts that join their letters.
            case .writing:
                scene {
                    text("hi 🚀 👩‍👩‍👧 🇫🇷 é", 48).at(Point(x: 240, y: 55))
                    text("سلام عليكم", 48).at(Point(x: 240, y: 135))
                    text("नमस्ते दुनिया", 44).at(Point(x: 240, y: 215))
                }
            case .gradients:
                scene {
                    RoundedRectangle(cornerRadius: 24).size(Size(width: 130, height: 90)).fill(Self.down)
                        .at(Point(x: 90, y: 75))
                    Circle().size(Size(width: 90, height: 90)).fill(Self.across).at(Point(x: 240, y: 75))
                    Self.star.stroke(Self.across, width: 6).frame(width: 90, height: 90).at(Point(x: 390, y: 75))
                    text("gradient", 72).fill(Self.across).at(Point(x: 240, y: 195))
                }
            // Shapes halfway to others, one of them part drawn.
            case .shapes:
                scene {
                    let progress = Track(0).linear(to: 1, over: .milliseconds(1400))
                    Morph(from: .circle, to: .rect(cornerRadius: 12), progress: progress).fill(Self.blue)
                        .frame(width: 120, height: 90).at(Point(x: 90, y: 135))
                    Morph(from: Self.star, to: .circle, progress: progress).fill(Self.pink)
                        .frame(width: 120, height: 120).at(Point(x: 240, y: 135))
                    Self.star.stroke(Self.light, width: 6).trim(to: progress).frame(width: 120, height: 120)
                        .at(Point(x: 390, y: 135))
                }
            case .lines:
                scene {
                    Line(from: .point(x: 40, y: 45), to: .point(x: 200, y: 45)).stroke(Self.down, width: 30)
                    Line(points: [
                        .point(x: 250, y: 70), .point(x: 320, y: 30), .point(x: 380, y: 80), .point(x: 440, y: 35),
                    ])
                    .radius(24).stroke(picture, width: 26)
                    Circle().size(Size(width: 50, height: 50)).fill(Self.blue).at(Point(x: 70, y: 210)).named("from")
                    RoundedRectangle(cornerRadius: 12).size(Size(width: 90, height: 50)).fill(Self.pink)
                        .at(Track(Point(x: 300, y: 220)).linear(to: Point(x: 460, y: 140), over: .milliseconds(1400)))
                        .named("to")
                    Line(
                        from: .place(of: "from", at: .trailing), through: .point(x: 190, y: 110),
                        to: .place(of: "to", at: .leading)
                    )
                    .stroke(Self.across, width: 6).inset(6).arrow(size: 20)
                }
            case .masks:
                scene {
                    Image(picture).size(Size(width: 200, height: 130), contentMode: .fill)
                        .mask { Circle().size(Size(width: 120, height: 120)) }.at(Point(x: 120, y: 80))
                    Rectangle().size(Size(width: 200, height: 130)).fill(Self.across).mask { text("mask", 72) }
                        .at(Point(x: 350, y: 80))
                    Image(picture).size(Size(width: 420, height: 90), contentMode: .fill).rotation(.degrees(3))
                        .at(Point(x: 240, y: 205))
                }
            case .effects:
                scene {
                    Circle().size(Size(width: 70, height: 70)).fill(Self.blue).shadow(color: Self.light, radius: 12)
                        .at(Point(x: 80, y: 75))
                    Stack(.layered) {
                        RoundedRectangle(cornerRadius: 14).size(Size(width: 130, height: 70)).fill(Self.pink)
                        text("Chip", 32)
                    }
                    .shadow(color: .black, radius: 8, x: 0, y: 10).at(Point(x: 230, y: 75))
                    Image(picture).size(Size(width: 110, height: 80)).blur(radius: 4).at(Point(x: 390, y: 75))
                    text("soft", 72).blur(radius: Track<Distance>(0).linear(to: 6, over: .milliseconds(1400)))
                        .at(Point(x: 240, y: 195))
                }
            case .glass:
                scene {
                    Image(picture).size(Size(width: 480, height: 270), contentMode: .fill).at(Point(x: 240, y: 135))
                    text("behind the glass", 48).at(Point(x: 240, y: 135))
                    Circle().size(Size(width: 130, height: 130)).glass(.clear).at(Point(x: 100, y: 135))
                    RoundedRectangle(cornerRadius: 30).size(Size(width: 200, height: 100)).glass(.regular)
                        .at(Point(x: 330, y: 135))
                }
            // Glass that turns, grows and moves over stripes.
            case .movingGlass:
                scene {
                    Stack(.horizontal, spacing: 0) {
                        for index in 0..<16 {
                            Rectangle().size(Size(width: 30, height: 270)).fill(index % 2 == 0 ? Self.pink : Self.blue)
                        }
                    }
                    .at(Point(x: 240, y: 135))
                    RoundedRectangle(cornerRadius: 20)
                        .size(
                            Track(Size(width: 100, height: 80)).linear(
                                to: Size(width: 220, height: 120), over: .milliseconds(1400))
                        )
                        .glass(.clear).rotation(Track(Angle.zero).linear(to: .degrees(40), over: .milliseconds(1400)))
                        .at(Track(Point(x: 140, y: 135)).linear(to: Point(x: 340, y: 135), over: .milliseconds(1400)))
                }
            // A circle on its way to being a card somewhere else.
            case .matched:
                scene {
                    let (hero, change) = (Namespace("hero"), Cue("change", at: .milliseconds(200)))
                    Run(from: Cue("start", at: .start), until: change) {
                        Circle().size(Size(width: 80, height: 80)).fill(Self.blue).at(Placement.scene(x: 80, y: 80))
                            .matchedGeometryEffect(id: "card", in: hero)
                    }
                    .animation(.linear, over: .seconds(1))
                    Run(from: change) {
                        RoundedRectangle(cornerRadius: 20).size(Size(width: 240, height: 130)).fill(Self.pink)
                            .matchedGeometryEffect(id: "card", in: hero).at(Placement.scene(x: 330, y: 180))
                    }
                    .animation(.linear, over: .seconds(1))
                }
            }
        }
    }
#endif
