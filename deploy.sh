#!/usr/bin/env bash
#
# Updates the app on a server that was set up with script/setup_server.
# Usage (on the server, as the same user): ./deploy.sh

set -euo pipefail

# Everything is inside main, so 'git pull' can safely change this file while it runs
main() {
  cd "$(dirname "${BASH_SOURCE[0]}")"
  local mise="$HOME/.local/bin/mise"
  [[ -x "$mise" ]] || { echo "mise not found. Run script/setup_server first." >&2; exit 1; }

  echo "==> Pulling the latest code from main"
  git pull --ff-only origin main

  echo "==> Installing Ruby and gems"
  "$mise" trust mise.toml
  "$mise" install
  "$mise" exec -- bundle install

  echo "==> Updating the database"
  RAILS_ENV=production "$mise" exec -- bin/rails db:prepare

  echo "==> Restarting the app and the job worker"
  sudo systemctl restart puma solid-queue

  local attempt
  for attempt in $(seq 1 30); do
    curl -fsS -o /dev/null http://127.0.0.1:3000/up 2>/dev/null && break
    if [[ $attempt -eq 30 ]]; then
      echo "The app did not start. See: sudo journalctl -u puma -n 50" >&2
      exit 1
    fi
    sleep 2
  done
  sleep 3
  if ! systemctl is-active --quiet solid-queue; then
    echo "The job worker is not running. See: sudo journalctl -u solid-queue -n 50" >&2
    exit 1
  fi

  echo "==> Deployed $(git log -1 --format='%h %s')"
}

main "$@"; exit
