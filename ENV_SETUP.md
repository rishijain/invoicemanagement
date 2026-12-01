# Environment Configuration Guide

The app reads its settings from `.env` in the project root. Git ignores this file.

## Local Setup

`./script/setup_local` walks you through creating it. To do it by hand:

1. Copy the example file: `cp .env.example .env`
2. Fill in your values. See [How to Get These Values](#how-to-get-these-values).
3. Get the refresh token. See [Google Sign-in](#google-sign-in).
4. Restart `bin/rails server` and `bin/jobs`.

If you also deploy from this Mac, the server gets a copy of this file. Use the Drive folder and sheet you want the server to use. The sheet's tab must be named `Sheet1`.

## Production Setup

`script/remote_setup` copies your local `.env` to a new server, which adds its own `SECRET_KEY_BASE`. It asks for any of the six API settings that are missing. To change the server's settings later, edit your local `.env`, run `script/remote_deploy` and choose **Update settings**. See `PRODUCTION_DEPLOYMENT.md`.

Do not add `DATABASE_URL` or `RAILS_ENV` to your local `.env`, because it is copied to the server. The database connects without a password, and the services set `RAILS_ENV`.

## Google Sign-in

After adding the OAuth client ID and secret to `.env`, run `bin/rails google:authorize`. It saves `GOOGLE_OAUTH_REFRESH_TOKEN` to `.env`. For production, then send your settings to the server with `script/remote_deploy`. Rails encrypted credentials are not used.

## How to Get These Values

### Google Drive Folder ID
1. Create a folder in Google Drive
2. Open the folder
3. Copy the ID from the URL: `https://drive.google.com/drive/folders/ABC123...`
4. The folder ID is: `ABC123...`

### Google Sheet ID
1. Create a Google Sheet
2. Copy the ID from the URL: `https://docs.google.com/spreadsheets/d/XYZ789.../edit`
3. The sheet ID is: `XYZ789...`

### Google OAuth Credentials
1. Go to [Google Cloud Console](https://console.cloud.google.com)
2. Create a project (or use existing)
3. Enable Google Drive API and Google Sheets API
4. Go to "APIs & Credentials" → "OAuth 2.0 Client IDs"
5. Create OAuth client ID (Desktop app)
6. Copy the Client ID and Client Secret

### Anthropic API Key
1. Go to [Anthropic Console](https://console.anthropic.com)
2. Create an API key
3. Copy the key (starts with `sk-ant-api03-`)

## Security Notes

- **Never commit `.env` to git** (already in `.gitignore`)
- `.env.example` is safe to commit (contains no secrets)
- A server set up with `script/remote_setup` uses the same Drive folder and sheet as your local setup
- Rotate API keys regularly
- Use read-only access where possible

## Verification

Check that a variable is loaded without displaying it:

```bash
bin/rails runner "puts ENV['GOOGLE_DRIVE_FOLDER_ID'].present?"
```

Should output `true`.
