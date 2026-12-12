public import SchemaCore

/// Renders the whole diagram directory.
public enum DiagramSiteRenderer {
    /// Plans, lays out, and renders every page plus `index.html` into `options.directory`.
    /// - Returns: Files sorted by path.
    public static func render(model: SchemaModel, options: DiagramOptions) throws(Diagnostics) -> [GeneratedFile] {
        let site = try PagePlanner.plan(model: model, options: options)
        let index = GeneratedFile(path: path("index.html", in: options.directory), contents: HTMLRenderer.renderIndex(site))
        let pages = site.pages.map { page in
            GeneratedFile(path: path("\(page.id).html", in: options.directory), contents: HTMLRenderer.renderPage(page, site: site))
        }
        return ([index] + pages).sorted()
    }

    private static func path(_ name: String, in directory: ProjectPath) -> ProjectPath {
        ProjectPath(components: directory.components + [name])
    }
}
