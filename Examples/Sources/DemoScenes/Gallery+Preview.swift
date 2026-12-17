#if os(macOS) && DEBUG
    import BlinkUI
    import SwiftUI

    #Preview("What Blink draws") {
        switch Result(catching: { try Gallery(typeface: Demo.geist(), horizon: Gallery.horizon()) }) {
        case .success(let gallery): ScenePlayer(gallery.scene).padding()
        case .failure(let error): SwiftUI.Text(verbatim: "The gallery's files didn't load: \(error)")
        }
    }
#endif
