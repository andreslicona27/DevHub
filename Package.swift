// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "DevHub", platforms: [.macOS(.v14)], products: [.executable(name: "DevHub", targets: ["DevHub"])], targets: [.executableTarget(name: "DevHub")], swiftLanguageVersions: [.v5])
