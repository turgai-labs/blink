// swift run BlinkDemo [video|web|compare|sheets|draft]...: with none, all of them, into out/.
#if os(macOS)
    try await Command.run(Array(CommandLine.arguments.dropFirst()))
#else
    print("BlinkDemo is a Mac tool: it writes videos and pictures with Core Animation and SwiftUI on macOS.")
#endif
