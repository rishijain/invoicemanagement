# Invoice Manager - Technical Documentation

A Rails app that reads invoice and receipt images with Claude, lets the user check the data, then uploads the image to Google Drive and appends a row to a Google Sheet.

**Stack:** Rails 8.1, Ruby 3.4.13, PostgreSQL (16 locally), Solid Queue, Active Storage (local disk), Anthropic API, Google Drive and Sheets APIs.

## Important notes

- **Uploads are bulk and asynchronous.** The upload form takes many images. Each image becomes an invoice with its own background jobs, so nothing is parsed inside the controller.
- **The image goes to Drive first, then Claude reads it.** The user reviews the data (with a link to the Drive image) before anything is written to the sheet.
- **Google uses OAuth** with a refresh token, not a service account.
- **All secrets come from environment variables (`.env`).** Rails encrypted credentials are not used. Never read, print or commit real values.
- **The server shares the local `.env`**, including the Drive folder and sheet. Test uploads add real rows.
- **The app has no login.** In production, Nginx basic auth protects it, so Puma must never be reachable directly.

## Pipeline

1. `InvoicesController#create` saves one invoice per image and enqueues one `DriveUploadJob` each, then redirects to the review page.
2. `DriveUploadJob` uploads the image to Drive, saves the link, then enqueues `InvoiceParseJob`.
3. `InvoiceParseJob` runs `InvoiceParser#parse` and saves `extracted_data`. The invoice stays `status: pending` (progress `needs_review`).
4. `/invoices/review` lists every invoice waiting for review: editable fields and an "Open image" link (Drive, new tab). Invoices still being prepared are counted, and failed ones have a **Try again** button (`InvoicesController#retry`).
5. **Approve & upload** (`InvoicesController#update`) saves the edits, sets `status: processing` and enqueues `SheetUpdateJob`. An invoice that isn't `pending` can't be approved again.
6. `SheetUpdateJob` appends the row and marks the invoice completed.

All three jobs skip work already marked complete, and use `retry_on StandardError` with 3 attempts. Invoices read and awaiting review under the older flow (parsed, not yet in Drive) still work: approving them runs `DriveUploadJob`, which then goes on to the sheet.

## Parsing and business rules

`app/services/invoice_parser.rb`:

- Model: `claude-haiku-4-5-20251001`
- Converts HEIC to JPEG, and resizes images to fit 2000x2000
- Asks for `particulars`, `date` (the invoice date), `total_amount`, `currency` and `invoice_type` (`restaurant`, `travel` or `other`)
- Reformats the date like `7-Feb-2025`

These rules are hardcoded:

| Field | Value |
|---|---|
| `type` | `debit` |
| `mode_of_transaction` | `rishi paid for it`. On the review page it can be changed to `rupali paid for it` or `paid via company account` |
| `restaurant` | classification `office`, description `meeting with client` |
| `travel` | classification `travel`, description `travel for meeting` |
| anything else | classification `other`, no description |
| `amount_usd` | the total, if the currency is USD |
| `amount_inr` | the total, for INR **and any other non-USD currency** |

## Data

One `invoices` table (see `db/schema.rb`) with an attached `image`.

- Status columns: `status` (overall), `parsing_status`, `drive_upload_status`, `sheet_update_status`
- `extracted_data` (jsonb): the parsed and edited fields
- Results: `google_drive_url`, `google_drive_file_id`, `google_sheet_row_number`, `google_sheet_url`
- `error_message`, `processed_at`

`/invoices` lists all invoices, filterable by `Invoice#progress`. The `needs_review` filter shows editable fields in the table, with an **Approve** link per row that saves that row and returns to the same list. `Invoice.awaiting_review` is the review page's scope.

Status helpers, `progress` and scopes are in `app/models/invoice.rb`.

## Google APIs

- Drive: uploads to `GOOGLE_DRIVE_FOLDER_ID`, named `Invoice <id> - <original filename>` (the invoice isn't read yet at upload time)
- Sheets: appends to `Sheet1!A:I`: date, particulars, type, classification, description, amount INR, amount USD, mode of transaction, Drive URL
- Scopes: `drive.file` and `spreadsheets`
- Rake tasks (`lib/tasks/google_oauth.rake`): `google:authorize`, `google:setup_sheet` (writes the header row), `google:test`

## Local development

Set up with `./script/setup_local` (macOS). Then:

```bash
bin/rails server -b 127.0.0.1   # terminal 1
bin/jobs                        # terminal 2: restart it after code changes
```

```bash
bin/rails db:prepare   # create or update the database, including the queue tables
bin/rails test
```

Settings (see `ENV_SETUP.md`):

```bash
ANTHROPIC_API_KEY=
GOOGLE_OAUTH_CLIENT_ID=
GOOGLE_OAUTH_CLIENT_SECRET=
GOOGLE_OAUTH_REFRESH_TOKEN=   # saved by google:authorize
GOOGLE_DRIVE_FOLDER_ID=
GOOGLE_SHEET_ID=
```

Keep `RAILS_ENV` and `DATABASE_URL` out of `.env`. If the Google OAuth app is External and in Testing, refresh tokens expire after 7 days.

## Deployment

Full guide: `PRODUCTION_DEPLOYMENT.md`.

Production is an Ubuntu server (24.04 or 26.04) reached by IP address: Nginx (HTTPS and basic auth) → Puma on `127.0.0.1:3000`, plus `bin/jobs`, with PostgreSQL on the same machine.

| Script | Runs on | Purpose |
|---|---|---|
| `script/remote_setup` | Mac | Creates the `deploy` user, clones `main`, copies `.env` if the server has none, runs `setup_server` |
| `script/remote_deploy` | Mac | Deploys code, updates settings, or both |
| `script/lib/remote.sh` | Mac | Shared by the two scripts above |
| `script/setup_server` | Server | Installs and configures everything. Safe to run again |
| `deploy.sh` | Server | Pulls `main`, installs gems, runs `db:prepare`, restarts `puma` and `solid-queue`, checks them |

- Nginx allows request bodies up to 200 MB (`client_max_body_size`), for bulk uploads. Re-run `setup_server` on an existing server to apply it.
- The Mac scripts use SSH password login and must work with macOS Bash 3.2.
- Updating settings replaces the server's `.env` with the local one, keeping the server's `SECRET_KEY_BASE` and saving `.env.backup`.
- The HTTPS certificate is a Let's Encrypt IP certificate, lasting about 6 days and renewed by Certbot's timer.
- Docker and Kamal are not used.

Not done yet: automatic off-server backups of the database, `storage/` and `.env`, and alerts for failed jobs or certificate renewal.

## Troubleshooting

On the server, logs are in the system journal: `sudo journalctl -u puma` and `sudo journalctl -u solid-queue`. Locally, see `log/development.log` and the `bin/jobs` terminal.

| Problem | What to check |
|---|---|
| Invoice isn't reaching Drive, being read, or reaching the sheet | `bin/jobs` (or the `solid-queue` service) is running; then failed jobs, below |
| HEIC conversion fails locally | `magick -list format \| grep HEIC`; if missing, `brew reinstall imagemagick` |
| Anthropic API error | 401: the key. 400: may be account credit or the image. 404: the model name or access |
| `invalid_grant` | Run `bin/rails google:authorize`, then for production `./script/remote_deploy` → "Update settings" |

Last failed jobs (add `RAILS_ENV=production` on the server):

```bash
bin/rails runner 'SolidQueue::FailedExecution.last(5).each { |f| puts "#{f.job.class_name}: #{f.error}" }'
```

## When making changes

- Check the diff for secrets before committing.
- Update this file, and `PRODUCTION_DEPLOYMENT.md` if deployment changes.
