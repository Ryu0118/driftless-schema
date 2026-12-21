internal import SchemaConfig
internal import SchemaCore
internal import SchemaGenerate
internal import SchemaRender

/// Renders the outputs selected by a `GenerationScope` into memory.
struct OutputPlanner {
    let model: SchemaModel
    let outputs: OutputsConfig
    let scope: GenerationScope
    /// The updated rules file when `firestore.manageRules` is on.
    var managedRules: GeneratedFile?
    /// The predicate fingerprints and unmanaged `allow`s when `firestore.manageRules` is on.
    var rulesGuard: RulesGuard?
    /// Non-fatal diagnostics of the run, passed through to the plan.
    var warnings: [DriftlessWarning] = []
    /// The field rules when `validation` is configured.
    var validation: ValidationSchema?

    /// Every configured output in scope, sorted by path. The diagram directory is owned only
    /// when diagrams are in scope, so a narrower run never treats diagram pages as stale.
    func plan() throws(Diagnostics) -> GenerationPlan {
        var collector = DiagnosticCollector()
        var files: [GeneratedFile] = []
        var owned: [ProjectPath] = []
        if scope.contains(.model), let path = outputs.model {
            files.append(GeneratedFile(path: path, contents: model.modelJSONText()))
        }
        if scope.contains(.accessors) {
            for options in outputs.swift {
                files += collector.runAll { () throws(Diagnostics) in
                    try [SwiftAccessorEmitter.emit(model: model, validation: validation, options: options)]
                } ?? []
            }
            for options in outputs.typeScript {
                files += collector.runAll { () throws(Diagnostics) in
                    try [TypeScriptAccessorEmitter.emit(model: model, validation: validation, options: options)]
                } ?? []
            }
            for options in outputs.kotlin {
                files += collector.runAll { () throws(Diagnostics) in
                    try [KotlinAccessorEmitter.emit(model: model, validation: validation, options: options)]
                } ?? []
            }
        }
        var plannedGuard: RulesGuard?
        if scope.contains(.rules), let managedRules {
            files.append(managedRules)
            if let rulesGuard {
                files.append(GeneratedFile(path: rulesGuard.lockFile, contents: PredicateLock.render(rulesGuard.predicates)))
                plannedGuard = rulesGuard
            }
        }
        if scope.contains(.diagrams), let diagrams = outputs.diagrams {
            files += collector.runAll { () throws(Diagnostics) in
                try DiagramSiteRenderer.render(model: model, options: diagrams)
            } ?? []
            owned.append(diagrams.directory)
        }
        try collector.throwIfFailed()
        return GenerationPlan(files: files.sorted(), ownedDirectories: owned, warnings: warnings, rulesGuard: plannedGuard)
    }
}
