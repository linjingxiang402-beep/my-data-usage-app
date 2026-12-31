// swift-tools-version:6.0
// 只用来在没有 Mac 的机器上测试 Core/ 里的计算和联网逻辑。
// App 和小组件由 MyDataUsage.xcodeproj 编译，直接包含同一份 Core/ 代码。
import PackageDescription

let package = Package(
    name: "MyDataUsageCore",
    platforms: [.iOS("26.0"), .macOS("15.0")],
    targets: [
        .target(name: "MyDataUsageCore", path: "Core"),
        .testTarget(name: "CoreTests", dependencies: ["MyDataUsageCore"], path: "Tests/CoreTests"),
    ],
    swiftLanguageModes: [.v5]
)
