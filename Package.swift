// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "HumanBrainMemo",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "MemoCore"),
        .executableTarget(name: "Memo", dependencies: ["MemoCore"]),
        .testTarget(name: "MemoCoreTests", dependencies: ["MemoCore"]),
    ]
)
