import Foundation
import PackagePlugin

/// Names the files in a target's `Resources` folder for its scenes: `Typeface.geist`, `ImageAsset.hero`.
@main struct BlinkResources: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: any Target) throws -> [Command] {
        let folder = target.directoryURL.appending(path: "Resources")
        // Every file in it, at any depth, but what a folder keeps for itself, as `.DS_Store`.
        let found = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
        // A file, or a link to one kept elsewhere: named as it is here, read where it is.
        var files: [(named: URL, kept: URL)] = []
        while let file = found?.nextObject() as? URL {
            let kept = file.resolvingSymlinksInPath()
            if try kept.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
                files.append((file, kept))
            }
        }
        files.sort { $0.named.path < $1.named.path }
        let written = context.pluginWorkDirectoryURL.appending(path: "Resources.swift")
        return [
            .buildCommand(
                displayName: "Naming \(target.name)'s resources",
                executable: try context.tool(named: "BlinkResourcesTool").url,
                arguments: [written.path] + files.map(\.named.path), inputFiles: files.flatMap { [$0.named, $0.kept] },
                outputFiles: [written])
        ]
    }
}
