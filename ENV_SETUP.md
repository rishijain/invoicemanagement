# Environment Configuration Guide

This app uses environment variables to configure Google Drive, Google Sheets, and Anthropic API settings. This allows you to use different values for development and production.

## Development Setup

1. **Copy the example file:**
   ```bash
   cp .env.example .env
   ```

2. **Edit `.env` with your development values:**
   ```bash
   nano .env
   ```

3. **Fill in your credentials:**
   ```env
   # Anthropic API
   ANTHROPIC_API_KEY=sk-ant-api03-YOUR-DEV-KEY

   # Google Drive Configuration (Development folder)
   GOOGLE_DRIVE_FOLDER_ID=your-dev-folder-id

   # Google Sheets Configuration (Development sheet)
   GOOGLE_SHEET_ID=your-dev-sheet-id

   # Google OAuth Credentials
   GOOGLE_OAUTH_CLIENT_ID=your-client-id.apps.googleusercontent.com
   GOOGLE_OAUTH_CLIENT_SECRET=your-client-secret
   ```

4. **Restart your Rails server and jobs:**
   ```bash
   # Terminal 1
   bin/rails server

   # Terminal 2
   bin/jobs
   ```

## Production Setup

`script/setup_server` creates `.env` on the server. It asks for the six API settings and generates `SECRET_KEY_BASE`. See `PRODUCTION_DEPLOYMENT.md`.

Do not add `DATABASE_URL` or `RAILS_ENV` to the server's `.env`. The database connects without a password, and the services set `RAILS_ENV`.

## Google Sign-in

After adding the OAuth client ID and secret to `.env`, run `bin/rails google:authorize`. It saves `GOOGLE_OAUTH_REFRESH_TOKEN` to `.env`. For production, set that token on the server too. Rails encrypted credentials are not used.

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
- Use different folders/sheets for dev/prod to avoid mixing data
- Rotate API keys regularly
- Use read-only access where possible

## Verification

Check that a variable is loaded without displaying it:

```bash
bin/rails runner "puts ENV['GOOGLE_DRIVE_FOLDER_ID'].present?"
```

Should output `true`.
