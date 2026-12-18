// swift-tools-version: 6.0
import PackageDescription

// Regras do app (sem tela): roda no iPad e também no Linux, para testar fora do Mac.
let package = Package(
    name: "CifrasCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "CifrasCore", targets: ["CifrasCore"]),
    ],
    targets: [
        .target(name: "CifrasCore"),
        .testTarget(name: "CifrasCoreTests", dependencies: ["CifrasCore"]),
    ]
)
