// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "modaTodo",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/ModaInnovation/ModaKit.git", exact: "0.8.0"),
    ],
    targets: [
        .executableTarget(
            name: "modaTodo",
            dependencies: [
                .product(name: "ModaAppCore", package: "ModaKit"),
                .product(name: "ModaDesign", package: "ModaKit"),
                .product(name: "ModaHotKey", package: "ModaKit"),
                .product(name: "ModaDiagnostics", package: "ModaKit"),
                .product(name: "ModaUpdate", package: "ModaKit"),
            ]
        ),
        .testTarget(name: "modaTodoTests", dependencies: ["modaTodo"]),
    ],
    swiftLanguageModes: [.v5]
)
