// swift-tools-version: 6.0
import PackageDescription

// Protocole, décodage, calculs, alertes et base locale. Rien ici ne dépend d'iOS : tout se teste sur Linux.
let package = Package(
    name: "VoltaCoeur",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "VoltaCoeur", targets: ["VoltaCoeur"])],
    targets: [
        // Sur Linux seulement : iOS fournit déjà le module SQLite3.
        .systemLibrary(name: "CSQLite"),
        .target(name: "VoltaCoeur", dependencies: [.target(name: "CSQLite", condition: .when(platforms: [.linux]))],
                resources: [.process("Ressources")]),
        .testTarget(name: "VoltaCoeurTests", dependencies: ["VoltaCoeur"]),
    ]
)
