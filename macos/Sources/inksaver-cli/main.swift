import Foundation
import InkSaverCore

// Usage: inksaver-cli input.pdf [output.pdf]
// Without an output path, writes "<name>-minimal-ink.pdf" next to the input.

let args = CommandLine.arguments
if args.count == 2, args[1] == "--version" || args[1] == "-v" {
    print("inksaver-cli \(AppVersion.current)")
    exit(0)
}
guard args.count >= 2 else {
    FileHandle.standardError.write("usage: inksaver-cli input.pdf [output.pdf]\n".data(using: .utf8)!)
    exit(2)
}

let input = URL(fileURLWithPath: args[1])
let output = args.count >= 3
    ? URL(fileURLWithPath: args[2])
    : input.deletingLastPathComponent()
        .appendingPathComponent(input.deletingPathExtension().lastPathComponent + "-minimal-ink.pdf")

do {
    let report = try InkCleaner.clean(input: input, output: output)
    print("\(input.lastPathComponent) -> \(output.path)")
    print(report.summary)
    if let before = InkMeter.coverage(of: input), let after = InkMeter.coverage(of: output), before > 0 {
        print(String(format: "ink coverage %.1f%% -> %.1f%% (%.0f%% less)",
                     before * 100, after * 100, (1 - after / before) * 100))
    }
} catch {
    FileHandle.standardError.write("error: \(error.localizedDescription)\n".data(using: .utf8)!)
    exit(1)
}
