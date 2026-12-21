// swift-tools-version: 6.0
//
// driftless: derive a canonical model, typed accessors, and ER diagrams from
// schema definitions (SQLite / Cloudflare D1 migrations, Drizzle exports,
// Firestore schema YAML).
//
// Dependency policy:
// - swift-argument-parser: CLI parsing for the thin `driftless` executable only.
// - Yams: YAML decoding for driftless.yml, relations.yml and firestore-schema.yml.
// - SQLite: the system library (`SQLite3` module on Apple platforms, `CSQLite`
//   system-library target on Linux).

import PackageDescription

let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InternalImportsByDefault"),
]

let package = Package(
    name: "driftless",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .executable(name: "driftless", targets: ["driftless"]),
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
            name: "driftless",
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
        .testTarget(
            name: "ValidationRuntimeTests",
            dependencies: ["SchemaPipeline", "SchemaConfig", "SchemaCore"],
            exclude: ["driftless.yml", "validation.yml", "Generated/Validation.generated.kt", "Kotlin"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
