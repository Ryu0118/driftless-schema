import ArgumentParser
import SchemaCore
import SchemaPipeline

/// Entry point. All logic lives in `SchemaPipeline`; this target only parses arguments,
/// prints diagnostics to stderr, and maps results to `DriftlessExitCode`.
@main
struct DriftlessCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "driftless",
        abstract: "Derive a canonical model, typed accessors, and ER diagrams from schema definitions.",
        subcommands: [Generate.self, Check.self, Render.self, Validate.self]
    )
}

/// Options shared by every subcommand.
struct GlobalOptions: ParsableArguments {
    @Option(name: .shortAndLong, help: "Path to driftless.yml. Its directory is the project root.")
    var config: String = "driftless.yml"
}

extension DriftlessCommand {
    struct Generate: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Write the model, accessors, and diagrams.")

        @OptionGroup var options: GlobalOptions

        @Flag(help: "Re-run configured Drizzle export commands before generating.")
        var refreshDrizzle = false

        @Option(
            name: .customLong("adopt"),
            help: ArgumentHelp(
                "Rewrite the managed rules region of this collection path even when it holds hand-written content. Repeatable.",
                valueName: "path"
            )
        )
        var adopt: [String] = []

        func validate() throws {
            _ = try adoptedPaths()
        }

        func run() throws {
            let session = try Session(configOption: options.config, allowProcesses: refreshDrizzle)
            try session.generate(scope: .all, refreshDrizzle: refreshDrizzle, adopting: adoptedPaths())
        }

        private func adoptedPaths() throws -> Set<CollectionPath> {
            var paths: Set<CollectionPath> = []
            for text in adopt {
                do {
                    try paths.insert(CollectionPath(parsing: text, location: nil))
                } catch {
                    throw ValidationError("--adopt: \(error.message)")
                }
            }
            return paths
        }
    }

    struct Check: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Fail (exit 1) if committed outputs differ from a fresh generation.")

        @OptionGroup var options: GlobalOptions

        func run() throws {
            try Session(configOption: options.config).check()
        }
    }

    struct Render: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Write only the diagram directory.")

        @OptionGroup var options: GlobalOptions

        func run() throws {
            try Session(configOption: options.config).generate(scope: .diagrams, refreshDrizzle: false)
        }
    }

    struct Validate: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Validate all inputs without writing anything.")

        @OptionGroup var options: GlobalOptions

        func run() throws {
            try Session(configOption: options.config).validate()
        }
    }
}
