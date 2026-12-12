public import SchemaCore

/// Splits the model into pages. See SPEC.md "Page splitting".
public enum PagePlanner {
    /// Throws `.diagramGroupUnknownTable` / `.diagramGroupOverlap` for invalid `options.groups`.
    public static func plan(model: SchemaModel, options: DiagramOptions) throws(Diagnostics) -> DiagramSite {
        let errors = GroupValidator.errors(groups: options.groups, model: model)
        guard errors.isEmpty else {
            throw Diagnostics(errors)
        }
        let catalog = SourceCatalog(model: model)
        var splitter = PageSplitter(catalog: catalog, options: options)
        let assembler = PageAssembler(catalog: catalog, pages: splitter.split())
        return DiagramSite(pages: assembler.diagramPages(), index: assembler.indexGraph(), title: options.title)
    }
}
