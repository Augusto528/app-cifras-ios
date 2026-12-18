// swift-tools-version: 6.0
import PackageDescription

// Regras do app (sem tela): roda no iPad e também no Linux, para testar fora do Mac.
let package = Package(
    name: "CifrasCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "CifrasCore", targets: ["CifrasCore"]),
    ],
    dependencies: [
        // Ler e gravar o .zip do backup (funciona no iPad e no Linux).
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", from: "0.9.19"),
    ],
    targets: [
        .target(name: "CifrasCore", dependencies: ["ZIPFoundation"]),
        .testTarget(name: "CifrasCoreTests", dependencies: ["CifrasCore"]),
    ]
)
