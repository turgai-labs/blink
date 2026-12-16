// swift run BlinkDemo [video|web|compare|sheets]...: with none, all of them, into out/.
#if canImport(SwiftUI)
    try await Command.run(Array(CommandLine.arguments.dropFirst()))
#else
    print("BlinkDemo draws with Core Animation and SwiftUI, so it runs on Apple platforms.")
#endif
