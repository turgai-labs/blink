# Blink

**Motion, written once in Swift, shown anywhere.**

> [!WARNING]
> Blink is at an early stage. Its API changes without notice between versions.

A Blink scene says what's on screen and how it moves: text, boxes and stacks, written as SwiftUI views are, whose
properties move along tracks from named cues. The same scene becomes a video, an SVG drawing that animates itself in a
web page with no JavaScript, a canvas in a page, or a live SwiftUI view, frame for frame the same.

![A ball is thrown in and turns to glass, a world spreads from where it lands, and the name Blink is traced over water of glass](Examples/bounce.webp)

That's a recording of one Blink scene. The scene itself as an SVG drawing, a file that plays by itself with no script,
is [`Examples/bounce.svg`](Examples/bounce.svg): `swift run Web` in `Examples` writes it.

It needs Swift 6.4. The video and SwiftUI outputs need macOS, iOS or visionOS 27; scenes, layout and SVG build anywhere
Swift does, Linux included.

```swift
struct Chip: Element {
    let word: String

    var body: some Element {
        Text(word).font(.system(size: 40, weight: .semibold))
            .padding(Insets(horizontal: 30, vertical: 14))
            .background(RoundedRectangle(cornerRadius: 22).fill(Color(sRGB: 0x112530)))
    }
}

let flies = Cue("flies", at: .milliseconds(1600))

let scene = Scene(length: .seconds(4)) {
    Circle().size(Size(width: 240, height: 240)).fill(Color(sRGB: 0x2864e8))
        .at(Point(x: 960, y: 680))
        .named("object")
    Stack(.horizontal, spacing: 16) {
        for word in ["Is", "it", "on", "time?"] {
            Chip(word: word)
                .at(Track(Placement.inLayout).hold(until: flies).slowInOut(to: .place(of: "object"), over: .milliseconds(800)))
        }
    }
    .at(Point(x: 960, y: 300))
}

try await VideoRenderer().render(scene, to: URL(filePath: "words.mp4"), format: .hevcP3)  // BlinkVideo
SceneView(scene)                                                                           // BlinkUI
let svg = SVGRenderer.drawing(of: Composition(scene, measure: .coreText))                  // BlinkWeb
```

The words sit in a row, each in its chip, as big as its text; at the cue each leaves its place and flies to the object.
Nothing in the scene says where a word is or how wide it is: Blink lays the scene out.

On a page, a scene plays by itself or follows a section as it's scrolled, forwards and back, with CSS and no script:

```swift
let opening = ScrollSection("opening")
section(.follows(opening)) {                              // taller than the window
    div(.class("stage")) {                                // held in place: position: sticky
        SceneSVG(composition, playing: .scrolling(opening))
    }
}
```

An element of the page itself, one the page lays out, is `Movable` as a scene's elements are, so one motion is for both:

```swift
extension Movable {
    func arrives() -> Moved { offset(rise).opacity(fade) }
}

Circle().arrives()                                                                  // in a scene

let arrives = PageAnimation(over: .seconds(8), playing: .loop) { $0.arrives() }     // in a page
style { arrives }                                                                   // once, in its head
p(.animated(arrives)) { "Hello" }
```

It's moved, scaled, turned and faded, each with its own curves; what only a drawing can have, as a blur, doesn't compile.
Any rule of the page's own wins over it, as one for `prefers-reduced-motion`.

What not every browser can move with CSS (a line whose path changes, text sliding along a path, glass or blur that
changes) stops the drawing with a message naming the element.

A `Video` in such a scene, or a shape filled with one, is the page's own `<video>`, between a drawing of what's behind it
and one of what's before it. Scrolling moves, cuts and fades it with the rest, while it plays by itself, looping and
silent. The scene is as wide as what holds it; to cover a window instead, size it by its class:
`.blink-scene { width: max(100vw, 160vh) }`. Nothing shows outside the scene's box. To have it show past a side, as
up under a page's navigation, say how far, in lengths: `.blink-scene { --blink-past-top: 4.5rem }`, and the same for
`-right`, `-bottom` and `-left`. It shows that far and no further, so the browser holds no more of a drawing than that.

A typeface given by its file goes into the drawing with only the glyphs the scene's text is set with, each keeping its
number and its width: for a few words, a twentieth of the file. One given by its address isn't in the drawing at all:
the page fetches it once, for every drawing that uses it.

A browser takes longer than a frame to draw with a typeface for the first time. So where a scene's text only shows
later, as a run's does, the drawing draws with its typeface from the first frame, by one of its letters nobody sees,
until the text itself shows; a scene whose text is there from the start has none. Asking the browser to load the
typeface doesn't do it. Measured in Safari.

A thing of a scene has a life: at any moment it's nothing, or it's there. It's nothing while it's outside a run it's
in, faded out, scaled to nothing or painted clear. A composition says each thing's lives from the scene's runs and
tracks, ahead of drawing any of it, and what changes of a thing changes inside a life:

```swift
composition.lives()[card]   // [from 2s until 5s: moved 2s–2.5s, moved 3s–4s, moved 4.5s–5s]
composition.shown         // the stretches anything of the scene lives in
```

A picture has only what's there at its moment, and what draws pictures one after another keeps something for a thing
exactly as long. The stage compares each picture with the last and tells what draws which things are new, which
changed and from what, which only moved, and which are as they were. Everything in a picture holds what it is by
itself and where it is, apart, a blurred, shadowed, masked or glass thing as much as a shape: one that only moved is
the same thing somewhere else, and what kept what it drew of it only places that. For a thing made from what's behind
it, the stage also says whether what's behind differs. What an output kept, and whether that's still good at this
size, stays the output's to know. `composition.pictures()` makes each picture from the last, working out
again only what the lives say may have changed between the two moments.

What's all behind something solid isn't drawn either, and that's worked out ahead too, beside the lives
(`composition.seen`): between two moments anything changes at, everywhere a thing may be is compared with what a solid
thing in front of it surely covers. Nothing is drawn to find it out and no frame is gone through, so a longer scene
takes no longer. It only ever says too little: where that can't be proven, the thing stays. A drawing is written once and then plays by itself, so it's written from the lives: each thing in it
is displayed for its lives and not outside them. Where nothing of the scene lives, all of the drawing is hidden: a
browser keeps a surface as big as a drawing for one that's only empty, and none for one that's hidden. Measured in
Safari. Where a page puts a drawing in a box of its own, it's that box the browser keeps a surface for, and only the
page can hide it, by `composition.shown`.

Which of the two a page should use depends on where the scene is. `SceneSVG` puts a scene in the page as elements of
the page, each piece that moves one of its own, which a browser can move without drawing it again: right for a scene
in front. Each piece that's moving is a surface of its own, though, and so is whatever the page draws over it. A
pattern repeated behind a page is better as `SVGRenderer.drawing(of:playing:)`, one drawing that moves by itself, set
as the page's CSS background: on [turg.ai](https://turg.ai) that took some 250 MB off what the page held as it's
scrolled, in Safari's engine and in Chrome, with the pattern moving as before.

A scene that follows the page's scrolling comes in pieces. With `SceneScript.source` in the page once, after its scenes,
only the pieces that can be seen where it's scrolled to are in the page, and the browser keeps nothing of the others;
without it the scene looks the same, with all of them there. A video with several files,
`try VideoAsset(name: "sky", sources: [av1, hevc, h264])`, lets each browser load the first it can play. Glass over a video, a mask on one, and a video in a scene that plays by
itself aren't drawn in a page.

## What a scene needs

A scene names the files it needs by using them, and says which they are before it's laid out for any renderer:

```swift
let scene = Scene(size: size, length: .seconds(4)) {
    Text("look").font(.custom(.geist, size: 40))
    Image(.hero)
}
scene.resources   // typefaces: [geist], images: [hero], videos: [], sounds: []
```

`.geist` and `.hero` come from the target's `Resources` folder, with `BlinkResources` among the target's plugins:

```swift
.target(name: "Scenes", dependencies: [.product(name: "Blink", package: "blink")],
        plugins: [.plugin(name: "BlinkResources", package: "blink")])
```

A font is a member of `Typeface`, a picture of `ImageAsset`, a video of `VideoAsset`, a sound of `AudioAsset`, each
named as its file is. Their bytes are written into the target as it's built, so a big video makes a slow build: one a
page loads is better given by its address, with `VideoAsset(name:url:…)`.

## How it fits together

```
Scene ──layout, once──▶ Composition ──at any moment──▶ Picture ──a stage──▶ video, SwiftUI, a page's canvas
 elements, tracks        layers and tracks, in points    what's seen
                                    └──────────────────────────────────────▶ SVG, its curves exact
```

| Module | What it is | Platforms |
| --- | --- | --- |
| `Blink` | Elements (`Text`, shapes, `Stack`, `Group`, `Run`, and parts you make), tracks, curves and cues, scenes and scene groups | Any, Linux included |
| `BlinkLayout` | A scene laid out once into a `Composition`: where every element is and how big, each value still a track; its `Picture` at any moment; and the `Stage` pictures are drawn on, one after another, on any `Output` | Any, Linux included |
| `BlinkGlassMap` | How glass bends what's behind it, from its shape's outline, in the standard library only: every output draws glass with it | Any, Linux included |
| `BlinkCoreText` | Text measured as Core Text lays it out, for the Apple renderers | Apple |
| `BlinkVideo` | Core Animation drawn offscreen into Metal, encoded with AVFoundation: HEVC or ProRes, sRGB or Display P3 10-bit; stills, contact sheets and wedges | Apple |
| `BlinkWeb` | SVG that animates itself with SVG's own animation; tracks become splines with the same curves, not samples; typefaces embedded | Any, Linux included |
| `BlinkResources` | A build plugin: the files in a target's `Resources` folder as values its scenes name, `.custom(.geist, size: 80)`, `Image(.hero)`. Each is read and checked as the target is built, so a file that's missing or isn't what it says doesn't build, and naming one can't fail | Any SwiftPM build |
| `BlinkUI` | `SceneView`: the scene in SwiftUI, playing or held at a frame | Apple |
| `BlinkWebCanvas`, a package of its own in `WebCanvas` | Scenes drawn on a page's canvas by Blink itself, as Embedded Swift in WebAssembly, with their video and sound | Browsers |

- **Elements.** `Text` is text, one line or more, in the font around it unless it has its own, set tighter or looser
  with the font's `.tracking(-0.04)`, a fraction of its size as CSS's `em` is. `.lineLimit(1)` says how many lines it may
  have and `.minimumScaleFactor(0.75)` how small it may be set to fit them in the width it's offered, as SwiftUI's
  do: its font's size is the one it's meant to have, and it's set smaller only as far as it's let. `Rectangle`,
  `RoundedRectangle`, `Capsule`, `Circle`, `Path` and any you make are shapes: every shape is filled, stroked, sized,
  drawn on, matched and put behind things by the same modifiers, and painted, inside or along its edge, with a colour, a
  `.linearGradient`, an image or a video: `Circle().fill(photo)`. `Text` is one too, its letters the outline:
  `Text("Blink").fill(photo)`, `Text("Blink").stroke(.white, width: 2).trim(to: track)`. In one colour it's drawn as
  text; painted any other way, as its letters' outlines. SVG has it as text either way, to select and read aloud. `Stack` lines elements up side by side, one under another, or
  layered on top of each other, moving as one. `Path` draws SVG path data, as icon sets ship it, filled or stroked and
  drawn on with `.trim`; text can be set along one with `.on(path, from:)`, each character turned the way it
  goes, as SVG's `textPath` and After Effects' Path Options set it. `Image` is a rectangle painted with a PNG, JPEG, WebP or AVIF `ImageAsset`, fitted into its size or filling it. `Video` is one painted with an MP4 or QuickTime `VideoAsset`, with its sound, and `Audio` an M4A, WAV or MP3 `AudioAsset`, which
  has no picture and takes no room. Neither has a playback of its own: each plays its file at its own moment, the
  time every element has, and its sound is mixed into the video. Both are `Media`, which alone has `.volume` and
  `.muted`: a volume given before a time modifier is on the clip's time, one given after on the scene's, and two are
  as loud as both together. Any element's time can be
  changed: `.playbackRate` runs it faster or slower, `.currentTime` is a track of which moment of it shows (freezes,
  ramps, running backwards), and `.loop(every:)` starts it again, with everything given before on that time. `Camera` holds what it
  films, as Motion Canvas' camera does: how close it is, and the point it's on, which comes to its middle; both can
  move, and a camera can sit anywhere, even inside a mask. `Camera(zoom:offset:)` is on a point so far from its
  middle. `Ground(size:)` is a space of a size, with elements placed on it by its points. `Group` groups elements with no layout of its own and gives each of
  them what it's given, as SwiftUI's does. `Run` is a stretch of the scene with its own time, and only that: what it holds is laid
  out as it would be with no run around it, so a point means the same point, in a row its own things take their
  places in the row, and what the run is given goes to each of them. So a group groups, a stack arranges space, and a
  run arranges time: for things with a time and a space of their own, a stack in a run. A part is a struct whose
  `body` is made of elements, as a SwiftUI view's is. Modifiers apply to what comes before them, as SwiftUI's do:
  `.padding`, `.frame`, `.background`, `.mask`, `.clipped`, `.font`, `.at`, `.offset`, `.scale`, `.rotation`, `.opacity`.
  Text can `.reveal(by:)` its characters, words or lines, as After Effects'
  text animators do.
- **Blur, shadow and glass.** `.blur(radius:)` softens an element and `.shadow(color:radius:x:y:)` puts a soft copy of
  its shape behind it, a glow when it isn't moved, both as SwiftUI's. `.compositingGroup()` has an element and what
  it holds drawn as one picture, so an opacity given after it fades all of it together, nothing of it showing
  through anything else of it. `.glass()` makes an element of glass, what's
  behind seen through its shape, and `.glassEffect(_:in:)` puts a pane of it behind one, `.regular` or `.clear`. Every
  radius can move along a track. Glass can be any shape and any size, longer than the scene too: its shape is its own,
  made once and kept while it only moves or fades, and each frame only what's behind it is read again. Glass that
  fades is still glass, as much of it shown as it's opaque.
- **Only what's seen.** An element wholly behind a solid shape isn't in the picture, while it stays behind it or
  only slides, so nothing is drawn or kept for it: in a drawing it isn't displayed for as long, and one that's never
  seen isn't written at all. What an output keeps to draw an element with, a layer or a texture, is there while the element is in the
  picture and gone with the first picture it isn't in.
- **Where things are.** An element sits where layout puts it unless `.at` says otherwise: a point, a point in the
  scene, another element's place (`.place(of:)`), one letter of a text (`.place(of:character:)`), or a mix of them, so it can move from its place in a stack to
  somewhere else along a track.
- **Lines.** `Line(from:to:)`, bent `through:` a point, turning once at an `elbow:`, or through `points:`, each a placement, so a line runs from
  one element to another (`.place(of: "agent", at: .trailing)`) and follows them as they move. `.stroke`, `.inset`,
  `.radius`, `.trim(from:to:)` to draw it on, as After Effects' Trim Paths and SwiftUI's `trim`, and `.arrow(at:)`. It's
  stroked with any paint a shape is, which goes across all of the line as it's drawn, its width included.
- **Values.** A property is a constant, a `Track`, an input given with each frame, from a simulation or from events as
  they happen, or made from others: `map`, `combine`, `delayed(by:)`, `switching(at:to:)` and `blending(to:by:)` make
  values of values, and a function of time is one too (sampled where Swift can't run).
- **Tracks and cues.** A track is where a value starts, then moves: `hold`, `linear`, `slowIn`, `slowOut`, `slowInOut`,
  `spring`, any Bézier, bent through a point or smooth through stops. A `Cue` names a moment; moves that start from it
  move when it moves: `.slowInOut(to: 1, at: drop, over: .seconds(0.4))` holds until the cue and moves from it. A
  `Tempo` names moments by their beat, `tempo.cue("drop", onBeat: 32)`, for a scene cut to music.
- **Transitions.** An element in a `Run` comes in as the run starts and goes out once it's cut, as SwiftUI's
  `.transition` says, when the run animates the change: `Run(from: title, until: next) { Text("Hello")
  .transition(.opacity) }.animation(.slowInOut, over: .seconds(0.4))`. `.move(edge:)` moves it by its own size and
  `.offset(y: 8)` by a set distance; `.animation(insertion:over:removal:over:)` has it go out another way than it
  comes in.
- **Shapes that change.** An outline is a value, as a colour is, so it moves as any other: `Morph(from: star, to: .circle,
  progress: track)` is a shape on its way from one to the other, filled or stroked. Rectangles, capsules and circles
  blend into each other in exact numbers; any other two by their points, corners kept.
- **One paint for every outline.** Every shape is filled and stroked with a colour, a gradient, an image or a video, and a line stroked:
  `Circle().fill(.linearGradient([.blue, .pink], from: .top, to: .bottom))`. A gradient goes across the frame, and a
  picture covers it unless it's `.fit`.
- **Matched geometry.** Elements given the same `.matchedGeometryEffect(id:in:)` take each other's frames as one run
  gives way to another: the one coming in starts in the frame of the one before and ends in its own, wherever layout put
  them. A box or any shape fills the frame, its outline becoming the other's: a circle becomes a card. Text, as big as
  what it says, is scaled to fit it. `properties: [.geometry, .color]` matches colours too. Scenes in a group are
  runs too: what has the same id in a scene and the next is carried from one to the other over the transition the
  next comes in with.
- **Scene groups.** `SceneGroup` plays scenes one after another; a scene comes in with the same transitions,
  `.transition(.push(from: .trailing), over: .milliseconds(600))`, overlapping the scene before, which goes out as the
  transition says.
- **One rule for playing.** `Playhead` is where a scene is as it plays: paused at a moment, or playing on from one. It
  has no clock: whoever shows the scene gives it the time and reads the moment, round to the start in a loop or held
  on the last frame once. The page's player and SwiftUI's both play by it.
- **More pixels than points.** `render(scene, to:, scale: 2)` and `stills(…, scale: 2)` draw a scene with so many
  pixels to each of its points: a 1080p scene as 4K, every letter and edge drawn at that size.
- **Types keep it honest.** Moments and lengths are never negative, opacities stay between 0 and 1, distances never go
  below zero, and only a scene makes its frames.

## Design

Blink is declarative: a scene says what is there and how it moves, and nothing else.

1. **A scene is a value,** made of elements as a SwiftUI view is made of views. Parts are structs with their inputs as
   stored properties, and modifiers wrap what comes before them.
2. **Layout first, then time,** as Core Animation and Lottie work. A scene is laid out once into a composition: layers
   whose values are still tracks, in the scene's points. A picture is the composition at a moment. Layout doesn't
   change over time, so tracks stay tracks and the web can draw their curves exactly. The price: a box that grows
   doesn't push its neighbours in a stack.
3. **Core knows nothing about rendering.** No drawing, no measuring, no platform. Renderers are interpreters of the
   composition, each drawing with its own engine; only the size of text comes from outside layout, from the engine that
   draws it.
4. **Layout has one meaning everywhere,** so every renderer puts every element in the same place.
5. **Identity is structural.** An element is known by its place in the scene, its kind and its place among its siblings
   (`stack-0 › Chip-2`), as a SwiftUI view is known by its place in its view's structure and a Mosaic piece by its kind
   and place. A name is the exception, given only where something has to point at one element.
6. **What renderers read is data.** A track is a chain of moves a renderer can inspect and translate exactly, as the
   web turns moves into SVG curves; a function of time is the escape hatch, and is sampled.
7. **Illegal states can't be written,** and effects live only in renderers.
8. **A thing is held as long as it's seen, and the compiler sees to it.** What an output keeps for an element can't be
   copied and frees itself, and a stage owns it: there while the element is in the picture, dropped with the first
   picture it isn't in. What's done outside Blink, drawing on an output, a page's sound, its video decoder, is asked
   through a token that only a scope makes and that can't be kept, returned or sent out of it. `BlinkLayout` turns on
   Swift's experimental `Lifetimes` feature for that; a package that uses Blink doesn't have to.
9. **A renderer lives in its platform's domain.** The stage and its output are a value that can't be copied or sent,
   and each platform says where it lives, in one word: `@MainActor` for SwiftUI, `@PageActor` in a page, a global actor
   on the page's own thread, and for a video, wherever it's called from.
10. **Words from motion and SwiftUI.** Elements become layers in a composition, as in After Effects and Lottie; scenes
   take SwiftUI's transitions; time is Fran's continuous time (Elliott and Hudak, 1997), with frames only where
   something is drawn.

## Compared

The same two scenes made with Blink, Lottie, Motion and GSAP, playing in Safari on a Mac with an M4. Memory is the
page's and the graphics process's together.

| A few chips coming in | Memory | Frames a second |
|---|---|---|
| An empty page | 30–31 MB | 60 |
| Plain CSS | 33 MB | 60 |
| Blink, as page elements | 33–34 MB | 60 |
| Motion 15.0 | 36 MB | 60 |
| Blink, as one SVG drawing | 94–102 MB | 60 |
| GSAP 3.15 | 94 MB | 57–60 |
| Lottie 5.13 | 109–110 MB | 60 |

| An earlier bounce, before its water | Memory | Frames a second |
|---|---|---|
| Blink, as one SVG drawing | 132 MB | 60 |
| Blink, as page elements | 132 MB | 60 |
| Lottie 5.13 | 167–169 MB | 60 |
| GSAP 3.15 | 172–173 MB | 38–43 |
| Motion 15.0 | 180–191 MB | 35–40 |

The other three were written by hand to match Blink's, and their glass is a blurred copy of the scene. The pages and
what measures them are in [`Examples/Compared`](Examples/Compared): `./run.sh` there.

## Try it

The examples are a package of their own, beside Blink's, as the Composable Architecture keeps its examples:

```sh
cd Examples
swift run Render   # the demo as videos, stills and sheets, into out/
swift run Web      # the examples as a small site, into out/web: open out/web/index.html
```

`Render` writes the demo, in Geist, as HEVC, HEVC in Display P3 10-bit and ProRes, stills of the same frames from Core
Animation and SwiftUI, a contact sheet and a wedge of three glow sizes; `swift run Render --help` lists them. `Web` writes
each scene's SVG with controls to play, pause and scrub it, and the demo's video beside its SVG. The gallery has a cell
for each kind of drawing, to compare the three outputs one thing at a time, and the intro fills Turgai's name with
pictures of the steppe, from Unsplash and credited in `Examples/Assets/Steppe/CREDITS.md`: `swift run Render intro`. Open `Examples` in Xcode
and choose the `DemoScenes` scheme to watch the scenes in Xcode's previews, with a `ScenePlayer` to play, pause and
scrub them.

In a web page, `WebCanvas` draws scenes on a canvas with Blink itself, as Embedded Swift in WebAssembly, played by a tag:
`<blink-scene scene="intro">`, or once with `playing="once"`. `WebCanvas/build.sh` builds its demo, whose scenes are at
`WebCanvas/web/component.html`, opened through a local web server.

A player lives where a page's players do: `@PageActor`, the page's own thread as a global actor, which is what
`@MainActor` is where the main actor runs. So all a player holds is touched only there, and the compiler checks it. A
player is made loaded, `try await CanvasPlayer.loaded(composition, canvas: "scene")`, after one call from plain code,
`CanvasPlayer.prepare()`, which has the page run what waits. What a page asks of it, to play, pause or seek, is answered
in the page's next turn, so each is waited for. How big its scene is and how long, `size` and `length`, never change, so
they're read at once.

A player of your own needs two things from its build:

- **A bigger stack.** WebAssembly's is 64 KB unless said, too little to lay a scene out. Give the linker the settings
  `WebCanvas/Package.swift` gives the demo, for 1 MB.
- **`wasm-opt`**, part of [Binaryen](https://github.com/WebAssembly/binaryen). Without it the file keeps its debug
  information, and is several times as big.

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

The demo's typeface, [Geist](https://github.com/vercel/geist-font) by The Geist Project Authors, is under the SIL Open
Font License 1.1: see [Fonts/Geist/OFL.txt](Fonts/Geist/OFL.txt).
