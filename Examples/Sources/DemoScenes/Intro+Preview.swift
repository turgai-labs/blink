#if os(macOS) && DEBUG
    import BlinkUI
    import SwiftUI

    #Preview("Turgai, filled with the steppe") {
        switch Result(catching: { try Intro(typeface: Demo.geist(), pictures: Intro.steppe()) }) {
        case .success(let intro): ScenePlayer(intro.scene).padding()
        case .failure(let error): SwiftUI.Text(verbatim: "The intro's files didn't load: \(error)")
        }
    }
#endif
