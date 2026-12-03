// swift-tools-version:5.9
import PackageDescription

// PDFium comes from prebuilt binaries (https://github.com/bblanchon/pdfium-binaries).
// Run scripts/fetch-pdfium.sh once before building.
let pdfiumLib = Context.packageDirectory + "/Vendor/pdfium/lib"

let package = Package(
    name: "InkSaver",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "InkSaver", targets: ["InkSaver"]),
        .executable(name: "inksaver-cli", targets: ["inksaver-cli"]),
    ],
    targets: [
        // C module: PDFium headers + a small save helper.
        .target(
            name: "CPDFium",
            path: "Sources/CPDFium",
            linkerSettings: [
                .unsafeFlags([
                    "-L", pdfiumLib, "-lpdfium",
                    // dev builds (swift run / Xcode) load the dylib from Vendor,
                    // the .app bundle loads it from Contents/Frameworks
                    "-Xlinker", "-rpath", "-Xlinker", pdfiumLib,
                    "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
                ]),
            ]
        ),
        // The cleaning rules - mirrors prototype/inksaver_pdfium.py.
        .target(name: "InkSaverCore", dependencies: ["CPDFium"]),
        // SwiftUI app.
        .executableTarget(name: "InkSaver", dependencies: ["InkSaverCore"]),
        // Command-line tool (testing, and the Print dialog's PDF service).
        .executableTarget(name: "inksaver-cli", dependencies: ["InkSaverCore"]),
    ]
)
