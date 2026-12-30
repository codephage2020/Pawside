// swift-tools-version: 5.9
import PackageDescription

// Provides SwiftPM / SourceKit-LSP support for the standalone `paw` CLI & MCP
// server (`tools/paw-cli`). For building the full macOS desktop app bundle
// (which links shared C++17 modules in `work/` and `voice/`), run:
//   bash macOS/package.sh
let package = Package(
    name: "Pawside",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "paw", targets: ["paw"])
    ],
    targets: [
        .executableTarget(
            name: "paw",
            path: "tools/paw-cli",
            sources: ["main.swift"]
        )
    ]
)
