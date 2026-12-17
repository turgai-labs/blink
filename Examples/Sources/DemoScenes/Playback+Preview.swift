#if os(macOS) && DEBUG
    import BlinkUI
    import SwiftUI

    #Preview("A clip playing, holding and playing on") {
        switch Result(catching: { try Playback(typeface: Demo.geist(), clip: Playback.clip()) }) {
        case .success(let playback): ScenePlayer(playback.scene).padding()
        case .failure(let error): SwiftUI.Text(verbatim: "The clip didn't load: \(error)")
        }
    }
#endif
