import SchemaCore

/// The error codes one YAML input file reports for each kind of structural problem.
struct YAMLErrorCodes {
    /// `driftless.yml`: one code per problem kind.
    static let config = YAMLErrorCodes(
        invalidYAML: .configInvalidYAML,
        unknownKey: .configUnknownKey,
        missingKey: .configMissingKey,
        invalidValue: .configInvalidValue
    )

    /// `relations.yml`: SPEC section 8 defines a single structural code for this file.
    static let relations = YAMLErrorCodes(
        invalidYAML: .relationsInvalidYAML,
        unknownKey: .relationsInvalidYAML,
        missingKey: .relationsInvalidYAML,
        invalidValue: .relationsInvalidYAML
    )

    /// Malformed YAML (syntax errors, duplicate keys).
    let invalidYAML: ErrorCode
    /// A key that is not allowed at its position.
    let unknownKey: ErrorCode
    /// A required key that is absent.
    let missingKey: ErrorCode
    /// A value of the wrong shape or outside its allowed set.
    let invalidValue: ErrorCode
}
