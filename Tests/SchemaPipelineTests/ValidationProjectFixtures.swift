import Foundation
import SchemaConfig
import SchemaCore
import SchemaPipeline

enum ValidationProject {
    static let rulesPath = "schema/validation.yml"
    static let swiftPath = "generated/Validation.generated.swift"
    static let typeScriptPath = "generated/validation.generated.ts"

    static let rules = """
    version: 1
    fields:
      user.displayName:
        normalize: [trim]
        length: { min: 1, max: 20, unit: grapheme }
      user.handle:
        normalize: [lowercase]
        pattern: '^[a-z0-9_]{1,20}$'
      book.title:
        length: { min: 1, max: 100, unit: grapheme }

    """

    static let config = """
    version: 1
    validation: schema/validation.yml
    outputs:
      swift:
        - path: generated/Validation.generated.swift
          namespace: Schema
          include: [validation]
      typescript:
        - path: generated/validation.generated.ts
          namespace: schema
          include: [validation]

    """

    static let modelOnlyConfig = """
    version: 1
    validation: schema/validation.yml
    outputs:
      model: generated/schema.json

    """

    static func makeFS(config: String = config, rules: String? = rules) -> FakeFileSystem {
        let fs = FakeFileSystem()
        fs.set("driftless.yml", config)
        if let rules {
            fs.set(rulesPath, rules)
        }
        return fs
    }

    /// A config with one SQL database (`main`) next to the validation rules.
    static func sqlConfig(outputs: String) -> String {
        """
        version: 1
        databases:
          - name: main
            migrations: db/main/migrations
        validation: schema/validation.yml
        outputs:

        """ + outputs
    }

    static func makeSQLFS(outputs: String, rules: String = rules) -> FakeFileSystem {
        let fs = makeFS(config: sqlConfig(outputs: outputs), rules: rules)
        fs.set("db/main/migrations/0001_init.sql", "CREATE TABLE posts (id INTEGER PRIMARY KEY, title TEXT NOT NULL);\n")
        return fs
    }

    static func path(_ raw: String) -> ProjectPath {
        TestSupport.path(raw)
    }

    static func isModified(_ drift: Drift) -> Bool {
        if case .modified = drift {
            return true
        }
        return false
    }

    static func offset(of needle: String, in text: String) -> Int? {
        guard let range = text.range(of: needle) else {
            return nil
        }
        return text.distance(from: text.startIndex, to: range.lowerBound)
    }
}
