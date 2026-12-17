#if os(macOS) && DEBUG
    import BlinkUI
    import SwiftUI

    #Preview("A line following a box") {
        ScenePlayer(LineFollowing().scene).padding()
    }
#endif
