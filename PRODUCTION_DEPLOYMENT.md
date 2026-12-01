# Production Deployment

The app runs at `https://<server IP>`, behind a username and password.

```
Browser ──HTTPS──▶ Nginx (password) ──▶ Puma on 127.0.0.1:3000 ──▶ PostgreSQL
                                        bin/jobs ──▶ Google Drive and Sheets
```

## Before you start

- An **Ubuntu 24.04 or 26.04** server with at least 2 GB of RAM, used only for this app.
- A **public IPv4 address that won't change**.
- A **`root` password that works over SSH**. No SSH keys are needed, and the setup does not change SSH login settings.
- A recovery console from your hosting provider is useful in case SSH stops working.
- Ports **22, 80 and 443** open in your hosting provider's firewall. Port 80 must stay open for certificate renewal.
- A `.env` on your Mac with the API settings listed in `ENV_SETUP.md`. It must not have a `DATABASE_URL` or `RAILS_ENV` line. For the refresh token, see [Google sign-in](#google-sign-in).
- The code you want on the server **pushed to `main`**, including these scripts. The server downloads it from the public GitHub repo, and needs no GitHub login.

The server gets a copy of your Mac's `.env`, so it uses the **same Drive folder and Google Sheet** as your Mac. Anything you save on either one goes to the same place. The sheet's tab must be named `Sheet1`.

## First-time setup

### 1. Run the setup script on your Mac

```bash
./script/remote_setup
```

It asks for the server's IP address, then:

1. logs in as `root` and creates the `deploy` user, with `sudo` access. The app runs as this user.
2. logs in as `deploy` and downloads the code
3. copies your `.env`, only if the server doesn't have one
4. runs `script/setup_server` on the server
5. checks from your Mac that the site asks for a password

**Setup does not check for uncommitted or unpushed changes.** The server gets whatever is on GitHub's `main`.

#### Passwords and questions

You type everything in your Mac's terminal. The scripts don't save any password.

- **SSH** asks for the `root` password, then the `deploy` password. On your first connection it also asks you to confirm the server's fingerprint.
- **The `deploy` password:** for a new user, you choose it. Use a long, random one, different for each server, and save it in your password manager. `sudo` asks for it, and it also works for SSH if password login is on. An existing password is not changed.
- **`sudo`** asks for the `deploy` password, possibly more than once.
- **The server setup** asks for an email for Let's Encrypt, any API setting missing from `.env`, and the website username and password. It asks you to confirm the firewall rules.

The server setup:

- installs PostgreSQL, Nginx, ImageMagick (with HEIC support), Ruby and Certbot
- turns on the firewall, allowing SSH, HTTP and HTTPS
- adds `SECRET_KEY_BASE` to the server's `.env` if needed, and creates the databases
- runs Puma and `bin/jobs` as the `puma` and `solid-queue` services, which restart after crashes and reboots
- gets an HTTPS certificate for the IP address and tests renewal

It is safe to run again. It keeps the `deploy` password, the server's settings and the website login. It rewrites the Nginx site and the two service files, so make lasting changes to those in the script.

### 2. Check that it works

1. Open `https://SERVER_IP`. It should ask for the username and password.
2. Upload an iPhone (HEIC) photo of an invoice.
3. Review the data and click **Save & Upload**.
4. Check that the image is in the Drive folder and a new row is in the sheet. Delete them if this was only a test.
5. Run `sudo reboot` on the server, wait a minute, and open the site again.

## Google sign-in

The server has no browser, so sign in on your Mac:

1. In Google Cloud Console, check the OAuth app's publishing status. If it is **External** and **Testing**, the login expires every 7 days. Change it to **In production** first. Google may show an "unverified app" warning or ask for more steps.
2. On your Mac, run `bin/rails google:authorize`. It saves `GOOGLE_OAUTH_REFRESH_TOKEN` to your Mac's `.env`.
3. If the server is already set up, run `./script/remote_deploy` and choose **Update settings**.

The client ID and secret in `.env` must be the same ones you used to sign in.

## Deploying and changing settings

On your Mac:

```bash
./script/remote_deploy
```

It asks for the server's IP address and what to do:

| Choice | Code on the server | Server's `.env` |
|---|---|---|
| **1. Deploy code** | Updated to the latest `main` | Unchanged |
| **2. Update settings** | Unchanged | Replaced with your Mac's |
| **3. Both** | Updated to the latest `main` | Replaced with your Mac's |

Each choice restarts the app and the job worker and checks that they are running. SSH and `sudo` ask for the `deploy` password.

**Deploying code:** push to `main` first. Choices 1 and 3 stop if you have uncommitted changes (including new files Git doesn't ignore) or commits that aren't on GitHub's `main`. They run `deploy.sh` on the server.

**Updating settings:** edit `.env` on your Mac, then choose 2. Don't edit the server's `.env`: the next update replaces it.

- The server keeps its own `SECRET_KEY_BASE`. Your Mac's file doesn't need one.
- Everything else comes from your Mac's file. Settings that exist only on the server are removed.
- The previous file is saved as `.env.backup` on the server. Each update overwrites that backup.

If the restart fails, nothing is rolled back. To restore the old settings, log in to the server as `deploy`:

```bash
cd ~/invoicemanagement
cp .env.backup .env
sudo systemctl restart puma solid-queue
```

A running app doesn't prove that new API keys or Google tokens work. Upload a test invoice to check.

## Running the scripts on the server instead

If you can't run the Mac scripts, log in to the server as `root`:

```bash
adduser deploy
usermod -aG sudo deploy
```

Then log in as `deploy`:

```bash
sudo apt-get update && sudo apt-get install -y git
git clone https://github.com/rishijain/invoicemanagement.git
cd invoicemanagement
./script/setup_server
```

It also asks for the server's public IP and all the API settings. To update the code later, run `./deploy.sh` in the same folder.

## Day-to-day

### Status and logs

```bash
systemctl status puma solid-queue nginx
sudo journalctl -u puma -f          # web app
sudo journalctl -u solid-queue -f   # background jobs
sudo tail -f /var/log/nginx/error.log
```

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

**If the IP address changes**, delete the old certificate on the server:

```bash
sudo certbot delete --cert-name invoicemanager
```

Then run `./script/remote_setup` on your Mac with the new address.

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
| `invalid_grant` or expired token | Sign in again, then update the settings (see [Google sign-in](#google-sign-in)) |
| Certificate request fails | The public IP is correct, and ports 80 and 443 are open in the provider's firewall |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | If you rebuilt the server or reused its IP, run `ssh-keygen -R SERVER_IP` on your Mac. If not, find out why before you connect |
| **429 Too Many Requests** | Nginx's limit on rapid requests. Wait a moment and try again |
