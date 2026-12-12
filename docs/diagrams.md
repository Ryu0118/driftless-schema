# Diagrams

Part of the [driftless](../README.md) documentation.

## Diagrams

`outputs.diagrams` writes self-contained HTML pages: an `index.html`, plus one page per database and one for the Firestore tree, split further when they are large. Each page is a static inline SVG with no JavaScript, no `<style>` element, no `style=` attribute, and no external resource. Pages therefore render on any static host, in a sandboxed iframe, or under a CSP as strict as `default-src 'none'`.

The screenshots below are the real pages generated for [`examples/blog`](../examples/blog/generated/diagrams), rendered in a headless browser. The example sets `maxNodesPerPage: 4`, deliberately small, so that page splitting is visible.

**Index page** ([`index.html`](../examples/blog/generated/diagrams/index.html)). One box per page lists up to 8 of its tables or collections and links to the page. An edge connects two pages that share at least one relation; hover it for the count. Thick solid edges cross sources (SQL and Firestore, or two databases); dashed edges stay within one source.

![Index page of the blog example](images/diagram-index.png)

**A SQL page** ([`sql-main-content.html`](../examples/blog/generated/diagrams/sql-main-content.html)): the declared `content` group of database `main`.

![The content page of the main database](images/diagram-sql-main-content.png)

**A page split off automatically** ([`sql-main-post-tags.html`](../examples/blog/generated/diagrams/sql-main-post-tags.html)): the join table and its neighbor.

![The post-tags page of the main database](images/diagram-sql-main-post-tags.png)

**The Firestore page** ([`firestore.html`](../examples/blog/generated/diagrams/firestore.html)):

![The Firestore page](images/diagram-firestore.png)

### Reading a page

| Element | Meaning |
|---|---|
| Gray header | SQL table, with `name TYPE` per column |
| Cyan header | SQL view, with column names only |
| Yellow header | Firestore collection: the `{docId}` row, then `name: type` per field, with map subfields as `settings.theme` |
| Dashed box | A node that lives on another page, or in another source. It links to that page. External nodes show only the bare name, so the external `posts` collection and the `posts` table look alike. |
| `•` before a row | Primary-key column, or the document id |
| `▸` before a row | The column or field is the source of a relation |
| Solid edge | FOREIGN KEY, or Firestore parent to subcollection |
| Dashed edge | Declared, `references`, or `mirror` relation |
| Arrowhead | Points at the referenced side. Referenced entities are laid out to the left of the entities that reference them. |

Hover an edge to see the columns it connects, such as `user_id -> id`.

### Page splitting

With `max = maxNodesPerPage`, each source (one SQL database, or the Firestore tree) is planned like this:

1. A source with at most `max` nodes (tables and views, or collections) is one page: `sql-<database>` or `firestore`.
2. A larger source is split:
   1. Each declared group becomes its own page, `sql-<database>-<group>`. In the example, `groups: { main: { content: [...] } }` produces `sql-main-content`.
   2. The remaining nodes are split into connected components. Each component with two or more nodes becomes a page named after its most connected node (`sql-main-post-tags`). A component larger than `max` is cut into chunks of `max`.
   3. Nodes left without a relation among the remaining nodes are packed into `sql-<database>-standalone`. In the example, `users` lands there, because the group took all of its neighbors.
3. A relation to a node on another page draws that node as a dashed box that links to its page.

Declared groups give you stable, meaningful pages; the automatic split keeps the rest readable. The exact algorithm and the deterministic layered layout are in [SPEC.md section 9](../SPEC.md#9-diagrams).

