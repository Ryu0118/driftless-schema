import Testing

/// One malformed `rules:` block: the lines of the block starting at the `rules:` key line.
struct RulesErrorCase: Sendable, CustomTestStringConvertible {
    var name: String
    var block: [String]

    var testDescription: String {
        name
    }

    init(_ name: String, _ block: [String]) {
        self.name = name
        self.block = block
    }
}

/// Every `firestore-invalid-rules` case of the spec's error table that fits the shared skeleton.
let invalidRulesCases: [RulesErrorCase] = [
    RulesErrorCase("write with create", ["rules:", "  write: public", "  create: deny"]),
    RulesErrorCase("write with update", ["rules:", "  write: public", "  update: deny"]),
    RulesErrorCase("write with delete", ["rules:", "  write: public", "  delete: authenticated"]),
    RulesErrorCase("write with all three", ["rules:", "  write: public", "  create: public", "  update: public", "  delete: public"]),
    RulesErrorCase("write and create next to a read", ["rules:", "  read: public", "  write: public", "  create: public"]),
    RulesErrorCase("owner names nothing", ["rules:", "  read: { owner: nothing }"]),
    RulesErrorCase("owner names a descendant docId", ["rules:", "  read: { owner: attachmentId }"]),
    RulesErrorCase("owner names a nested field", ["rules:", "  read: { owner: theme }"]),
    RulesErrorCase("owner names a dotted field path", ["rules:", "  read: { owner: settings.theme }"]),
    RulesErrorCase("owner names an integer field", ["rules:", "  read: { owner: count }"]),
    RulesErrorCase("owner names a map field", ["rules:", "  read: { owner: settings }"]),
    RulesErrorCase("args name nothing", ["rules:", "  read: { predicate: { name: canEdit, args: [ghost] } }"]),
    RulesErrorCase("args name a descendant docId", ["rules:", "  read: { predicate: { name: canEdit, args: [attachmentId] } }"]),
    RulesErrorCase("args name a field", ["rules:", "  read: { predicate: { name: canEdit, args: [authorId] } }"]),
    RulesErrorCase("one bad arg among good ones", ["rules:", "  read: { predicate: { name: canEdit, args: [userId, ghost] } }"]),
    RulesErrorCase("validate is a quoted string", ["rules:", "  read: public", "  validate: \"true\""]),
    RulesErrorCase("validate is a number", ["rules:", "  read: public", "  validate: 1"]),
    RulesErrorCase("validate is a list", ["rules:", "  read: public", "  validate: [true]"]),
    RulesErrorCase("everyone instead of public", ["rules:", "  read: everyone"]),
    RulesErrorCase("private", ["rules:", "  read: private"]),
    RulesErrorCase("keyword in another case", ["rules:", "  read: Public"]),
    RulesErrorCase("boolean instead of keyword", ["rules:", "  read: true"]),
    RulesErrorCase("number instead of keyword", ["rules:", "  read: 1"]),
    RulesErrorCase("list instead of keyword", ["rules:", "  read: [public]"]),
    RulesErrorCase("empty string", ["rules:", "  read: ''"]),
    RulesErrorCase("bad value on a later operation", ["rules:", "  read: public", "  delete: nobody"]),
    RulesErrorCase("empty block", ["rules: {}"]),
    RulesErrorCase("only read deny", ["rules:", "  read: deny"]),
    RulesErrorCase("only write deny", ["rules:", "  write: deny"]),
    RulesErrorCase("only validate", ["rules:", "  validate: true"]),
    RulesErrorCase("all four deny", ["rules:", "  read: deny", "  create: deny", "  update: deny", "  delete: deny"]),
]
