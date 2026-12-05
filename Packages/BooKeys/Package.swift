// swift-tools-version:5.9
// SPDX-License-Identifier: GPL-3.0-or-later
import PackageDescription

// BooKeys: the keyboard's logic (layouts, shift, key positions), with no UIKit, so its tests run with `swift test`.
// BooUI: the SwiftUI keyboard drawn by both the keyboard extension and the app's preview (iOS only).
let package = Package(
    name: "BooKeys",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "BooKeys", targets: ["BooKeys"]),
        .library(name: "BooUI", targets: ["BooUI"]),
    ],
    targets: [
        .target(name: "BooKeys"),
        .target(name: "BooUI", dependencies: ["BooKeys"]),
        .testTarget(name: "BooKeysTests", dependencies: ["BooKeys"]),
    ]
)
