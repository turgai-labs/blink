# Blink

**Motion, written once in Swift, shown anywhere.**

> [!WARNING]
> Blink is at an early stage. Its API changes without notice between versions.

A Blink scene says what's on screen at each moment: boxes and text whose properties move along tracks, starting from
named cues. The same scene becomes a video, an SVG drawing that animates itself in a web page with no JavaScript, or a
live SwiftUI view, frame for frame the same.

```swift
let card = Cue("card", at: 3.3)

let scene = Scene(length: 6) {
    Box("object", size: Track(Size(240, 240)).hold(until: card).slowInOut(to: Size(560, 200), over: 0.8))
        .at(Point(960, 680))
        .radius(Track<Distance>(120).hold(until: card).slowInOut(to: 36, over: 0.8))
        .fill(Color(sRGB: 0x2864e8))
        .glow(Color(sRGB: 0x79a7ff), radius: 22, opacity: 0.8)
    Text("title", "Train 17:02", font: Font(size: 44, weight: .semibold))
        .at(Point(960, 652))
        .opacity(Track<Opacity>(0).hold(for: 3.8).slowInOut(to: 1, over: 0.6))
}

try await Video.Renderer().render(scene, to: URL(filePath: "card.mp4"), format: .hevcP3)  // BlinkVideo
let svg = SVG.drawing(of: scene)                                                           // BlinkWeb
SceneView(scene)                                                                           // BlinkUI
```

## How it fits together

A scene is values, and a picture is a pure function of a scene and a frame: the same frame gives the same picture,
anywhere, in any order. Each output reads scenes and nothing else.

| Module | What it is | Platforms |
| --- | --- | --- |
| `Blink` | Scenes, marks (`Box`, `Text`, `Group`, `Run`), tracks, curves and cues, and a scene's picture at any frame | Any, Linux included |
| `BlinkVideo` | Core Animation drawn offscreen into Metal, encoded with AVFoundation: HEVC or ProRes, sRGB or Display P3 10-bit; stills, contact sheets and wedges | Apple |
| `BlinkWeb` | SVG that animates itself with SVG's own animation; tracks become splines with the same curves, not samples | Any, Linux included |
| `BlinkUI` | `SceneView`: the scene in SwiftUI, playing or held at a frame | Apple |

Each output re-exports `Blink`, so one import is enough.

- **Marks.** A `Box` is a rounded rectangle, filled or outlined, with an optional glow; a `Text` is a line in the system
  typeface. A `Group` moves, scales and fades what it holds; a `Run` is a stretch of the scene with its own time, from a
  start until a cut.
- **Values.** A property is a constant, a `Track`, a function of time (sampled where Swift can't run), or an input given
  with each frame, from a simulation or from events as they happen.
- **Tracks and cues.** A track is where a value starts, then moves: `hold`, `linear`, `slowIn`, `slowOut`, `slowInOut`,
  `spring`, or any Bézier. A `Cue` names a moment; moves that start from it move when it moves.
- **Types keep it honest.** Moments and lengths are never negative, opacities stay between 0 and 1, distances never go
  below zero, and only a scene makes its frames.

## Try it

```sh
swift run BlinkDemo
```

writes into `out/`: the demo as HEVC, HEVC in Display P3 10-bit and ProRes; `demo.html`, the video beside its SVG;
stills of the same frames from Core Animation and SwiftUI; a contact sheet; and a wedge of three glow sizes.

## The name

Named after the astronomical technique of blinking between images to reveal motion.

Astronomers use a blink comparator to alternate between photographs of the same stars taken at different times: what
stays put is a star, what jumps is moving. Clyde Tombaugh found Pluto that way in 1930. NASA's *Cygnus Loop* blink
alternates two Hubble pictures of a supernova's remains, taken in 2001 and 2020, and its shock wave moves before your eyes.

Any resemblance to a certain Californian punk rock band is entirely intentional.

Its design owes a great deal to Craig Reynolds' ASAS, the Actor/Scriptor Animation System (SIGGRAPH 1982), which
animated parts of *Tron*: scripts as programs, named cues, animation control independent of the display, and
"newtons", animated numbers that hold their future as a chain of curves, which Blink calls tracks.

## License

Apache License, Version 2.0. See [LICENSE.txt](LICENSE.txt).
