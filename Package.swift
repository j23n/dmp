// swift-tools-version: 6.0
import PackageDescription

/// The library modules and what each one builds on (CLAUDE.md, "Module map").
let libraries: [(name: String, dependencies: [String])] = [
    ("Model", []),
    ("Mail", ["Model"]),
    ("Directory", ["Model"]),
    ("Letters", ["Model"]),
    ("Storage", ["Model"]),
    ("Engine", ["Model", "Mail", "Directory", "Letters", "Storage"]),
]

let package = Package(
    name: "DeletemepleaseKit",
    defaultLocalization: "en",
    platforms: [.iOS("26.0"), .macOS("26.0")],
    products: libraries.map { .library(name: $0.name, targets: [$0.name]) },
    targets: libraries.map { library in
        .target(
            name: library.name,
            dependencies: library.dependencies.map { .init(stringLiteral: $0) },
            resources: library.name == "Directory" ? [.process("Resources")] : []
        )
    } + libraries.map { library in
        .testTarget(
            name: "\(library.name)Tests",
            dependencies: (library.dependencies + [library.name]).map { .init(stringLiteral: $0) }
        )
    } + [
        // Runs only against the local mail server that `make test-mail` starts.
        .testTarget(name: "MailServerTests", dependencies: ["Engine", "Mail", "Model", "Directory", "Letters", "Storage"]),
    ]
)
