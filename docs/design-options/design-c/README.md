# Design C: Console

**Idea:** a compact dark tool for someone who processes many invoices.

**Different because:** full-width top bar, dark palette, monospace type, form as a dense grid, list as status-first rows.

**Trade-offs**
- Shows the most on one screen, and status and amount stand out.
- Dark only, and the console style will not suit every user.
- Monospace takes more width, and the small labels and details are less comfortable to read.
- The list is no longer a table: there are no column headers, so each value carries its own label (hidden for particulars and amount).
- Uses installed monospace fonts. No new JavaScript or font files.

Pages: [upload](upload.html), [review](review.html), [list](list.html).
