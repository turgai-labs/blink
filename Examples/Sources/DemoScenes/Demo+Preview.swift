#if os(macOS) && DEBUG
    import BlinkUI
    import SwiftUI

    #Preview("Demo") {
        switch Result(catching: Demo.geist) {
        case .success(let typeface): ScenePlayer(Demo(label: "Preview", typeface: typeface).scene).padding()
        case .failure(let error): SwiftUI.Text(verbatim: "Geist didn't load: \(error)")
        }
    }
#endif
