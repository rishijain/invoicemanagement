# Invoice Manager

A Rails app for invoices and receipts. Upload an image, review the data Claude reads from it, then save: the image goes to Google Drive and a row is added to a Google Sheet.

## Local setup (macOS)

Run this in your own terminal. It walks you through the whole setup and is safe to run again:

```bash
./script/setup_local
```

Then start these in two terminals and open http://localhost:3000:

```bash
bin/rails server -b 127.0.0.1
bin/jobs
```

## Tests

```bash
bin/rails test
```

## Deployment

From your Mac, using SSH password login:

```bash
./script/remote_setup    # set up a new server
./script/remote_deploy   # deploy code, update settings, or both
```

The server gets a copy of your `.env`, so it uses the same Drive folder and sheet as your Mac.

## Documentation

- [ENV_SETUP.md](ENV_SETUP.md): settings and where to find them
- [PRODUCTION_DEPLOYMENT.md](PRODUCTION_DEPLOYMENT.md): server setup and maintenance
- [CLAUDE.md](CLAUDE.md): technical notes
