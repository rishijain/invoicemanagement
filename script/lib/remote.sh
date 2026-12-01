# Shared by script/remote_setup and script/remote_deploy. Runs on your Mac.
# Must work with the Bash 3.2 that comes with macOS.

REPO_URL="https://github.com/rishijain/invoicemanagement.git"
APP_DIR_NAME="invoicemanagement"   # in the deploy user's home folder
APP_USER="deploy"
LOCAL_ENV=".env"

SERVER_IP=""
SSH_SOCKET_DIR=""

say()  { printf '  %s\n' "$1"; }
die()  { printf '\nERROR: %s\n' "$1" >&2; exit 1; }
step() { printf '\n==> %s\n' "$1"; }

ask_server_ip() {
  while true; do
    read -r -p "  Server IP address: " SERVER_IP || die "No IP address given."
    [[ "$SERVER_IP" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] && return 0
    say "That is not an IPv4 address."
  done
}

# Checks your Mac's .env without showing anything in it
check_local_env() {
  [[ -f "$LOCAL_ENV" ]] || die "No $LOCAL_ENV file in $PWD. See ENV_SETUP.md."
  local key
  for key in DATABASE_URL RAILS_ENV; do
    ! grep -qE "^[[:space:]]*(export[[:space:]]+)?$key=" "$LOCAL_ENV" ||
      die "Remove the $key line from $LOCAL_ENV, then run this again. Nothing on the server was changed."
  done
}

# One connection per user is opened and reused, so SSH asks for each password once.
# Only password login is used. Local SSH keys are not offered.
ssh_run() {
  ssh -o ControlPath="$SSH_SOCKET_DIR/%C" \
    -o PubkeyAuthentication=no \
    -o PreferredAuthentications=password,keyboard-interactive \
    -o ServerAliveInterval=30 \
    "$@"
}

close_connections() {
  [[ -n "$SSH_SOCKET_DIR" ]] || return 0
  local user
  for user in root "$APP_USER"; do
    ssh_run -O exit "$user@$SERVER_IP" >/dev/null 2>&1 || true
  done
  rm -rf "$SSH_SOCKET_DIR"
}

connect() {
  local user="$1"
  if [[ -z "$SSH_SOCKET_DIR" ]]; then
    # A short path: socket paths have a small length limit
    SSH_SOCKET_DIR=$(mktemp -d /tmp/remote-ssh.XXXXXX)
    trap close_connections EXIT
  fi
  say "Connecting as $user. SSH asks for the password of $user."
  ssh_run -o ControlMaster=yes -o ControlPersist=yes -f -N "$user@$SERVER_IP" ||
    die "Could not log in as $user@$SERVER_IP. Check the IP address and password, and that SSH password login is allowed for this user."
}

# Wraps text in single quotes, so the server's shell receives it unchanged
quote() {
  printf "'"
  printf '%s' "$1" | sed "s/'/'\\\\''/g"
  printf "'"
}

# Runs a Bash script on the server, with a terminal so it can ask questions.
# Usage: run_script USER SCRIPT [ARGUMENTS...]
run_script() {
  local user="$1" command arg
  command="bash -c $(quote "$2") remote"
  shift 2
  for arg in "$@"; do
    command="$command $(quote "$arg")"
  done
  ssh_run -t "$user@$SERVER_IP" "$command"
}

# Copies your Mac's .env to a file in the app folder that only its owner can read.
# The contents go straight into the SSH connection and are never shown.
upload_env() {
  local target="$1" size
  size=$(wc -c < "$LOCAL_ENV" | tr -d '[:space:]')
  ssh_run "$APP_USER@$SERVER_IP" "cd $APP_DIR_NAME && umask 077 && rm -f $target && cat > $target && [ \$(wc -c < $target) -eq $size ] || { rm -f $target; exit 1; }" \
    < "$LOCAL_ENV" || die "Could not copy $LOCAL_ENV to the server."
}
