# Production Deployment

The app runs at `https://<server IP>`, behind a username and password.

```
Browser ──HTTPS──▶ Nginx (password) ──▶ Puma on 127.0.0.1:3000 ──▶ PostgreSQL
                                        bin/jobs ──▶ Google Drive and Sheets
```

## Before you start

- An **Ubuntu 24.04 or 26.04** server with at least 2 GB of RAM.
- A **public IPv4 address that won't change**.
- Ports **22, 80 and 443** open in your hosting provider's firewall. Port 80 must stay open for certificate renewal.
- The six API settings listed in `ENV_SETUP.md`. For the refresh token, see [Google sign-in](#google-sign-in).
- The code you want to deploy pushed to `main`.

## First-time setup

### 1. Create a `deploy` user

Log in to the server as `root`. These commands assume you log in with an SSH key.

```bash
adduser deploy
usermod -aG sudo deploy
rsync --archive --chown=deploy:deploy ~/.ssh /home/deploy
```

`adduser` asks for a password. `sudo` will ask for it later.

From your own computer, check that `ssh deploy@SERVER_IP` works. Keep the `root` session open until it does.

### 2. Clone and run the setup script

As `deploy`:

```bash
sudo apt-get update && sudo apt-get install -y git
git clone https://github.com/rishijain/invoicemanagement.git
cd invoicemanagement
./script/setup_server
```

The script asks for the server's public IP, an email for Let's Encrypt, the six API settings, and the website username and password. It then:

- installs PostgreSQL, Nginx, ImageMagick (with HEIC support), Ruby and Certbot
- turns on the firewall, allowing SSH, HTTP and HTTPS
- creates `.env` and the databases
- runs Puma and `bin/jobs` as the `puma` and `solid-queue` services, which restart after crashes and reboots
- gets an HTTPS certificate for the IP address and tests renewal

It is safe to run again. It keeps saved settings and the existing login. It rewrites the Nginx site and the two service files, so make lasting changes to those in the script.

### 3. Turn off SSH password login (recommended)

Only after `ssh deploy@SERVER_IP` works with your key:

```bash
printf 'PasswordAuthentication no\nPermitRootLogin no\n' | sudo tee /etc/ssh/sshd_config.d/00-hardening.conf
sudo sshd -t && sudo systemctl restart ssh
```

Keep your current session open and check a new login before closing it.

### 4. Check that it works

1. Open `https://SERVER_IP`. It should ask for the username and password.
2. Upload an iPhone (HEIC) photo of an invoice.
3. Review the data and click **Save & Upload**.
4. Check that the image is in the Drive folder and a new row is in the sheet.
5. Run `sudo reboot`, wait a minute, and open the site again.

## Google sign-in

The server has no browser, so sign in on your Mac:

1. In Google Cloud Console, check the OAuth app's publishing status. If it is **External** and **Testing**, the login expires every 7 days. Change it to **In production** first. Google may show an "unverified app" warning or ask for more steps.
2. On your Mac, run `bin/rails google:authorize`. It saves `GOOGLE_OAUTH_REFRESH_TOKEN` to your Mac's `.env`.
3. Copy that value into the server's setup script when it asks, or into the server's `.env`.

The client ID and secret on the server must be the same ones you used to sign in. Use a separate Drive folder and sheet for production. The sheet's tab must be named `Sheet1`.

## Updating the app

Push to `main`, then on the server:

```bash
cd ~/invoicemanagement
./deploy.sh
```

## Day-to-day

### Status and logs

```bash
systemctl status puma solid-queue nginx
sudo journalctl -u puma -f          # web app
sudo journalctl -u solid-queue -f   # background jobs
sudo tail -f /var/log/nginx/error.log
```

### Change settings

Edit `~/invoicemanagement/.env`, then run `sudo systemctl restart puma solid-queue`.

### Rails console

```bash
cd ~/invoicemanagement
RAILS_ENV=production bin/rails console
```

### Website logins

```bash
sudo htpasswd -B /etc/nginx/.htpasswd NAME    # add a user, or change a password
sudo htpasswd -D /etc/nginx/.htpasswd NAME    # remove a user
```

No restart is needed. The app does not record which user uploaded an invoice.

## HTTPS certificate

Certificates for IP addresses last about **6 days**. Certbot's timer renews them automatically and reloads Nginx.

```bash
sudo certbot certificates                       # expiry date
systemctl list-timers snap.certbot.renew.timer  # next run
sudo certbot renew --dry-run                    # test renewal
sudo journalctl -u snap.certbot.renew           # renewal logs
```

If the browser warns about the certificate, check that port 80 is open and read the renewal logs.

**If the IP address changes**, delete the old certificate and run the script again:

```bash
sudo certbot delete --cert-name invoicemanager
./script/setup_server
```

## Backups

**Backups are not automatic.** Back up these three and keep copies off the server:

- the main database
- `storage/`, which holds the uploaded images
- `.env`

```bash
cd ~/invoicemanagement
(umask 077
 pg_dump -Fc invoicemanager_production > ~/db-$(date +%F).dump
 tar -czf ~/files-$(date +%F).tar.gz storage .env)
```

The archive contains your secrets, so store it somewhere private.

## Troubleshooting

| Problem | What to check |
|---|---|
| **502 Bad Gateway** | The app is not running: `sudo journalctl -u puma -n 50` |
| Invoices are not reaching Drive or the sheet | `sudo journalctl -u solid-queue -n 50` |
| `invalid_grant` or expired token | Sign in again (see [Google sign-in](#google-sign-in)), update `.env`, restart both services |
| Certificate request fails | The public IP is correct, and ports 80 and 443 are open in the provider's firewall |
| **429 Too Many Requests** | Nginx's limit on rapid requests. Wait a moment and try again |
