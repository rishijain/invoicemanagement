# Invoice Manager - Technical Documentation

A Rails app that saves invoice and receipt images to Google Drive, reads them with Claude, lets the user check the data, then appends a row to a Google Sheet.

**Stack:** Rails 8.1, Ruby 3.4.13, PostgreSQL (16 locally), Solid Queue, Active Storage (local disk), Anthropic API, Google Drive and Sheets APIs.

## Important notes

- **Parsing is synchronous.** `InvoiceParser` runs inside the controller. There is no parsing job.
- **The image goes to Drive before any review.** It is uploaded as soon as it is received and stays there, even if reading fails or the user never saves.
- **The user reviews data before the sheet row is added.** Background jobs run only after **Save & Upload**.
- **Google uses OAuth** with a refresh token, not a service account.
- **All secrets come from environment variables (`.env`).** Rails encrypted credentials are not used. Never read, print or commit real values.
- **The server shares the local `.env`**, including the Drive folder and sheet. Test uploads add real Drive files, and saving them adds real rows.
- **The app has no login.** In production, Nginx basic auth protects it, so Puma must never be reachable directly.

## Pipeline

1. `InvoicesController#create` saves the invoice and image, uploads the image to Drive (`DriveUploader`), then runs `InvoiceParser#parse`. Both happen inside the request.
   - The Drive upload is limited to 30 seconds. If it fails, parsing still runs, `drive_upload_status` stays `pending` and the review page says so.
   - If parsing fails, it saves `error_message` and redirects to the upload form. The Drive file and its link are kept.
2. The show page displays an editable form. The invoice stays `status: pending` until it is saved.
3. `InvoicesController#update` saves the edits and enqueues `DriveUploadJob`.
4. `DriveUploadJob` uploads the image only if it isn't in Drive yet, then enqueues `SheetUpdateJob`.
5. `SheetUpdateJob` appends the row and marks the invoice completed.

`DriveUploadJob` skips invoices whose parsing isn't complete. Both jobs do nothing for an invoice already in the sheet, and use `retry_on StandardError` with 3 attempts. `SheetUpdateJob` holds a row lock while appending, so two jobs for one invoice add one row.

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

`/invoices` lists all invoices, filterable by `Invoice#progress`.

Status helpers, `progress` and scopes are in `app/models/invoice.rb`.

## Google APIs

- Drive: uploads to `GOOGLE_DRIVE_FOLDER_ID`, named `Invoice <id> - <random UUID>.jpg` (always `.jpg`, whatever the image type). The app never renames or deletes files. A retry after a lost response can leave a second copy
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

- The Mac scripts use SSH password login and must work with macOS Bash 3.2.
- Updating settings replaces the server's `.env` with the local one, keeping the server's `SECRET_KEY_BASE` and saving `.env.backup`.
- The HTTPS certificate is a Let's Encrypt IP certificate, lasting about 6 days and renewed by Certbot's timer.
- Docker and Kamal are not used.

Not done yet: automatic off-server backups of the database, `storage/` and `.env`, and alerts for failed jobs or certificate renewal.

## Troubleshooting

On the server, logs are in the system journal: `sudo journalctl -u puma` and `sudo journalctl -u solid-queue`. Locally, see `log/development.log` and the `bin/jobs` terminal.

| Problem | What to check |
|---|---|
| Invoice isn't reaching Drive or the sheet | `bin/jobs` (or the `solid-queue` service) is running; then failed jobs, below |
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
