// swift-tools-version: 6.0
//
// schemagraph: derive a canonical model, typed accessors, and ER diagrams from
// schema definitions (SQLite / Cloudflare D1 migrations, Drizzle exports,
// Firestore schema YAML). See SPEC.md.
//
// Dependency policy (see docs/DECISIONS.md):
// - swift-argument-parser: CLI parsing for the thin `schemagraph` executable only.
// - Yams: YAML decoding for schemagraph.yml, relations.yml and firestore-schema.yml.
// - SQLite: the system library (`SQLite3` module on Apple platforms, `CSQLite`
//   system-library target on Linux).

import PackageDescription

let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InternalImportsByDefault"),
]

let package = Package(
    name: "schemagraph",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .executable(name: "schemagraph", targets: ["schemagraph"]),
        .library(name: "SchemaCore", targets: ["SchemaCore"]),
        .library(name: "SchemaSQLite", targets: ["SchemaSQLite"]),
        .library(name: "SchemaFirestore", targets: ["SchemaFirestore"]),
        .library(name: "SchemaRender", targets: ["SchemaRender"]),
        .library(name: "SchemaGenerate", targets: ["SchemaGenerate"]),
        .library(name: "SchemaConfig", targets: ["SchemaConfig"]),
        .library(name: "SchemaPipeline", targets: ["SchemaPipeline"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.5.0"),
        .package(url: "https://github.com/jpsim/Yams.git", from: "6.0.0"),
    ],
    targets: [
        // Linux only: system SQLite (headers in the default include path; apt: libsqlite3-dev).
        .systemLibrary(
            name: "CSQLite",
            path: "Sources/CSQLite",
            providers: [
                .apt(["libsqlite3-dev"]),
                .yum(["sqlite-devel"]),
            ]
        ),
        .target(
            name: "SchemaCore",
            swiftSettings: swiftSettings
        ),
        .target(
            name: "SchemaSQLite",
            dependencies: [
                "SchemaCore",
                .target(name: "CSQLite", condition: .when(platforms: [.linux])),
            ],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "SchemaFirestore",
            dependencies: [
                "SchemaCore",
                .product(name: "Yams", package: "Yams"),
            ],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "SchemaRender",
            dependencies: ["SchemaCore"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "SchemaGenerate",
            dependencies: ["SchemaCore"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "SchemaConfig",
            dependencies: [
                "SchemaCore",
                .product(name: "Yams", package: "Yams"),
            ],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "SchemaPipeline",
            dependencies: [
                "SchemaCore",
                "SchemaSQLite",
                "SchemaFirestore",
                "SchemaRender",
                "SchemaGenerate",
                "SchemaConfig",
            ],
            swiftSettings: swiftSettings
        ),
        .executableTarget(
            name: "schemagraph",
            dependencies: [
                "SchemaPipeline",
                "SchemaCore",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(name: "SchemaCoreTests", dependencies: ["SchemaCore"]),
        .testTarget(name: "SchemaSQLiteTests", dependencies: ["SchemaSQLite", "SchemaCore"]),
        .testTarget(name: "SchemaFirestoreTests", dependencies: ["SchemaFirestore", "SchemaCore"]),
        .testTarget(name: "SchemaRenderTests", dependencies: ["SchemaRender", "SchemaCore"]),
        .testTarget(name: "SchemaGenerateTests", dependencies: ["SchemaGenerate", "SchemaCore"]),
        .testTarget(name: "SchemaConfigTests", dependencies: ["SchemaConfig", "SchemaCore"]),
        .testTarget(name: "SchemaPipelineTests", dependencies: ["SchemaPipeline", "SchemaCore"]),
    ],
    swiftLanguageModes: [.v6]
)
