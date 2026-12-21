public import SchemaCore

/// The `outputs` section; every output is optional.
public struct OutputsConfig: Sendable, Hashable {
    /// Canonical model JSON file.
    public var model: ProjectPath?
    /// Swift accessor files, in declaration order.
    public var swift: [SwiftAccessorOptions]
    /// TypeScript accessor files, in declaration order.
    public var typeScript: [TypeScriptAccessorOptions]
    /// Kotlin accessor files, in declaration order.
    public var kotlin: [KotlinAccessorOptions]
    /// Diagram pages.
    public var diagrams: DiagramOptions?

    /// Creates an outputs section.
    public init(
        model: ProjectPath? = nil,
        swift: [SwiftAccessorOptions] = [],
        typeScript: [TypeScriptAccessorOptions] = [],
        kotlin: [KotlinAccessorOptions] = [],
        diagrams: DiagramOptions? = nil
    ) {
        self.model = model
        self.swift = swift
        self.typeScript = typeScript
        self.kotlin = kotlin
        self.diagrams = diagrams
    }
}
