#if os(macOS) && DEBUG
    import BlinkUI
    import SwiftUI

    #Preview("What Blink draws") {
        ScenePlayer(Gallery(typeface: Demo.geist, horizon: Gallery.horizon).scene).padding()
    }
#endif
