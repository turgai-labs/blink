#if os(macOS) && DEBUG
    import BlinkUI
    import SwiftUI

    #Preview("Demo") {
        ScenePlayer(Demo(label: "Preview", typeface: Demo.geist).scene).padding()
    }
#endif
