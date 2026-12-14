# Design options

Three static mockups of the upload, review and invoice list pages, with the same fields, actions, columns and made-up sample data. The running app is unchanged. Open any `.html` file in a browser; no server or network is needed.

| Design | Look | Review form | Invoice list |
|---|---|---|---|
| [A: Ledger](design-a/README.md) | Centred paper sheet, cream and oxblood, serif | Labels beside ruled lines, one column | Ruled table |
| [B: Workspace](design-b/README.md) | Dark sidebar, indigo on cool grey, system sans | Three grouped panels | Card grid |
| [C: Console](design-c/README.md) | Top bar, dark theme, monospace | Dense bordered grid | Status-first rows |

Screenshots are in [`screenshots/`](screenshots/), at desktop (1280px) and phone (390px) width.

## Applying any of them

- The app serves no stylesheet today (no asset pipeline gem, so `application.css` is a 404). The CSS would need a `<style>` block in the layout, a file in `public/`, or an asset pipeline gem.
- The views would swap inline styles for classes, and the layout would gain the two navigation links.
- None of the designs needs new JavaScript, downloaded fonts or a CSS framework.
