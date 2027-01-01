// swift-tools-version: 6.0
import PackageDescription

// Protocole, décodage, calculs et alertes. Aucune dépendance à iOS : tout se teste sur Linux.
let package = Package(
    name: "VoltaCoeur",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "VoltaCoeur", targets: ["VoltaCoeur"])],
    targets: [
        .target(name: "VoltaCoeur", resources: [.process("Ressources")]),
        .testTarget(name: "VoltaCoeurTests", dependencies: ["VoltaCoeur"]),
    ]
)
