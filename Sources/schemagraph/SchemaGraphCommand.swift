import ArgumentParser

/// Entry point. All logic lives in `SchemaPipeline`; this target only parses arguments,
/// prints diagnostics to stderr, and maps results to `SchemaGraphExitCode`.
@main
struct SchemaGraphCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "schemagraph",
        abstract: "Derive a canonical model, typed accessors, and ER diagrams from schema definitions.",
        subcommands: [Generate.self, Check.self, Render.self, Validate.self]
    )
}

/// Options shared by every subcommand.
struct GlobalOptions: ParsableArguments {
    @Option(name: .shortAndLong, help: "Path to schemagraph.yml. Its directory is the project root.")
    var config: String = "schemagraph.yml"
}

extension SchemaGraphCommand {
    struct Generate: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Write the model, accessors, and diagrams.")

        @OptionGroup var options: GlobalOptions

        @Flag(help: "Re-run configured Drizzle export commands before generating.")
        var refreshDrizzle = false

        func run() throws {
            fatalError("unimplemented")
        }
    }

    struct Check: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Fail (exit 1) if committed outputs differ from a fresh generation.")

        @OptionGroup var options: GlobalOptions

        func run() throws {
            fatalError("unimplemented")
        }
    }

    struct Render: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Write only the diagram directory.")

        @OptionGroup var options: GlobalOptions

        func run() throws {
            fatalError("unimplemented")
        }
    }

    struct Validate: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Validate all inputs without writing anything.")

        @OptionGroup var options: GlobalOptions

        func run() throws {
            fatalError("unimplemented")
        }
    }
}
