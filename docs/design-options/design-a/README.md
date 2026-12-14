# Design A: Ledger

**Idea:** the app as a page from an accounts book.

**Different because:** centred sheet with a masthead, warm paper palette, serif type, label-beside-line form, ruled table.

**Trade-offs**
- Closest to the current views, so the least work: the table and form markup carry over.
- The review page is long, and underlined fields look less obviously editable than boxes.
- On a phone the table restacks with CSS, using a `data-label` attribute on each cell. Screen readers may then stop treating it as a table.
- Uses installed serif fonts (Palatino or Georgia), so it varies a little by device. No new JavaScript or font files.

Pages: [upload](upload.html), [review](review.html), [list](list.html).
