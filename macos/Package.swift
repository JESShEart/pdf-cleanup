// swift-tools-version:5.9
import PackageDescription

// qpdf comes from Homebrew. Run scripts/setup-qpdf.sh once before building:
// it installs qpdf if needed and links it into Vendor/qpdf.
let qpdf = Context.packageDirectory + "/Vendor/qpdf"

let package = Package(
    name: "InkSaver",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "InkSaver", targets: ["InkSaver"]),
        .executable(name: "inksaver-cli", targets: ["inksaver-cli"]),
    ],
    targets: [
        // The cleaning engine (C++ on qpdf) behind a plain C interface.
        // Mirrors prototype/inksaver.py.
        .target(
            name: "CInkCore",
            path: "Sources/CInkCore",
            cxxSettings: [
                .unsafeFlags(["-I", qpdf + "/include"]),
                .define("POINTERHOLDER_TRANSITION", to: "4"),
            ],
            linkerSettings: [
                .unsafeFlags([
                    "-L", qpdf + "/lib", "-lqpdf",
                    // the .app bundle loads qpdf and its dependencies from Contents/Frameworks
                    "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
                ]),
            ]
        ),
        // Swift API around the engine, plus the text safety check and ink estimate.
        .target(name: "InkSaverCore", dependencies: ["CInkCore"]),
        // SwiftUI app.
        .executableTarget(name: "InkSaver", dependencies: ["InkSaverCore"]),
        // Command-line tool (testing, and the Print dialog's PDF service).
        .executableTarget(name: "inksaver-cli", dependencies: ["InkSaverCore"]),
    ],
    cxxLanguageStandard: .cxx17
)
