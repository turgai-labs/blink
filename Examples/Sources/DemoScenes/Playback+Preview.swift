#if os(macOS) && DEBUG
    import BlinkUI
    import SwiftUI

    #Preview("A clip playing, holding and playing on") {
        ScenePlayer(Playback(typeface: Demo.geist, clip: Playback.clip).scene).padding()
    }
#endif
