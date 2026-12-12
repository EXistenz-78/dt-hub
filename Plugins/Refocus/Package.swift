// swift-tools-version: 6.2
import PackageDescription

// The Refocus plug-in of DT Hub (docs/superpowers/specs/2026-12-12-refocus-plugin-design.md).
let package = Package(
  name: "Refocus",
  platforms: [.macOS(.v26)],
  products: [.library(name: "Refocus", type: .dynamic, targets: ["Refocus"])],
  dependencies: [.package(name: "PluginKit", path: "../../PluginKit")],
  targets: [
    // Every plug-in carries its own copy of the kit and of the design system; `moduleAliases` gives them
    // names of their own, so two plug-ins (and the app) do not define the same classes twice in one process.
    .target(
      name: "Refocus",
      dependencies: [
        .product(name: "DTHubPluginKit", package: "PluginKit", moduleAliases: ["DTHubPluginKit": "RefocusKit"]),
        .product(name: "DTHubDesign", package: "PluginKit", moduleAliases: ["DTHubDesign": "RefocusDesign"]),
      ]),
    .testTarget(name: "RefocusTests", dependencies: ["Refocus"]),
  ]
)
