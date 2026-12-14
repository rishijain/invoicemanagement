# Design B: Workspace

**Idea:** a familiar business tool with everything grouped.

**Different because:** sidebar navigation, indigo and cool grey, system sans, form in three panels, list as cards.

**Trade-offs**
- Fields are easy to scan and tap, and most of the review form fits on one desktop screen.
- Cards are harder to compare down a column than a table, and the list gets long, especially on a phone.
- Needs the most new markup: fieldsets on the review page and cards in place of the table. The panel headings (Invoice, Category, Amount and payment) are new copy.
- Uses CSS grid and flexbox. No new JavaScript or font files.

Pages: [upload](upload.html), [review](review.html), [list](list.html).
