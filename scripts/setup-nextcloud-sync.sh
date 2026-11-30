#!/usr/bin/env bash
set -euo pipefail

# Optional two-way sync of one Nextcloud folder into the shared workspace,
# via nextcloudcmd on a systemd timer. Safe to re-run (e.g. to change the
# account or the app password).
#
# Values come from the environment, or are prompted for when run interactively:
#   NC_URL           concrete instance URL, e.g. https://<inst>.academiccloud.de
#                    (files.academiccloud.de only redirects; the CLI can't use it)
#   NC_USER          username shown when the app password was created
#   NC_APP_PASSWORD  app password (SSO logins don't work for the CLI)
#   NC_REMOTE_PATH   remote folder, default /RStudio-Server
#
# On a VM that already syncs, all of them can be left out: NC_URL and
# NC_REMOTE_PATH come from the installed unit, NC_USER and NC_APP_PASSWORD from
# the ~/.netrc entry for that host. Rolling out a change to the unit is then
# the same command on every VM, with no credentials to handle:
#   ./scripts/setup-nextcloud-sync.sh
#
# Anything passed explicitly wins over what is found. Interactively the found
# credentials are offered as the default, so a re-run can still change the
# account or the app password; pass NC_URL to change the instance. With nothing
# to reuse and no terminal (cloud-init) the script does nothing, so a VM can be
# provisioned first and the sync enabled later.

BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$BASE"

NC_URL="${NC_URL:-}"
NC_USER="${NC_USER:-}"
NC_APP_PASSWORD="${NC_APP_PASSWORD:-}"
NC_REMOTE_PATH="${NC_REMOTE_PATH:-}"

UNIT=/etc/systemd/system/nextcloud-sync.service

# A re-run with nothing set picks up what the installed unit is configured for,
# so a change to the unit rolls out with no arguments at all. This does parse a
# file the script generates itself, hence the echo: a misparse has to be visible
# rather than silently reconfiguring what the VM syncs.
if [[ ( -z "$NC_URL" || -z "$NC_REMOTE_PATH" ) && -f "$UNIT" ]]; then
  mapfile -t from_unit < <(sed -n \
    's/^ExecStart=.*nextcloudcmd .*--path *"\([^"]*\)" *"\([^"]*\)" *"\([^"]*\)".*/\1\n\3/p' \
    "$UNIT")
  if [[ ${#from_unit[@]} -eq 2 ]]; then
    NC_URL="${NC_URL:-${from_unit[1]}}"
    NC_REMOTE_PATH="${NC_REMOTE_PATH:-${from_unit[0]}}"
    echo "Using the settings from $UNIT: ${NC_URL} ${NC_REMOTE_PATH}"
  else
    echo "WARNING: could not read the sync settings from $UNIT." >&2
  fi
fi

# The credentials are resolved further down, once ~/.netrc is known: they may
# already be there, which is what makes a non-interactive re-run possible.
if [[ -z "$NC_URL" ]]; then
  if [[ ! -t 0 ]]; then
    echo "Nextcloud sync not configured (no NC_URL and no unit to reuse) - skipping."
    exit 0
  fi
  read -rp "Nextcloud instance URL (https://<inst>.academiccloud.de): " NC_URL
fi

NC_REMOTE_PATH="${NC_REMOTE_PATH:-/RStudio-Server}"

NC_URL="${NC_URL%/}"
NC_HOST="${NC_URL#*://}"
NC_HOST="${NC_HOST%%/*}"
if [[ "$NC_HOST" == "files.academiccloud.de" ]]; then
  echo "ERROR: files.academiccloud.de only redirects to your institution's instance." >&2
  echo "       Use the concrete URL, e.g. https://<inst>.academiccloud.de." >&2
  exit 1
fi
NC_REMOTE_PATH="/${NC_REMOTE_PATH#/}"
NC_REMOTE_PATH="${NC_REMOTE_PATH%/}"

if [[ ! -f .env ]]; then
  echo "ERROR: .env not found. Copy .env.example to .env and edit it first." >&2
  exit 1
fi
set -a
source "$BASE/.env"
set +a

# Run the sync as the host account behind PUID, the uid code-server writes as,
# so synced files and files created in the IDEs have the same owner.
SYNC_USER="$(getent passwd "$PUID" | cut -d: -f1)"
if [[ -z "$SYNC_USER" ]]; then
  echo "ERROR: no host account with uid PUID=$PUID (from .env)." >&2
  exit 1
fi
SYNC_HOME="$(getent passwd "$SYNC_USER" | cut -d: -f6)"
NETRC="$SYNC_HOME/.netrc"

# Re-running only to pick up changes to the unit must not mean handling the app
# password again, so read what ~/.netrc already holds for this host.
netrc_user=""
netrc_password=""
if sudo test -f "$NETRC"; then
  mapfile -t found < <(sudo awk -v host="$NC_HOST" '
    $1 == "machine"            { inhost = ($2 == host); next }
    inhost && $1 == "login"    { login = $2 }
    inhost && $1 == "password" { password = $2 }
    END { if (login != "" && password != "") print login "\n" password }
  ' "$NETRC")
  if [[ ${#found[@]} -eq 2 ]]; then
    netrc_user="${found[0]}"
    netrc_password="${found[1]}"
  fi
fi

# Interactively the existing entry is only the default, so a re-run can still
# change the account or the app password; without a terminal it is used as is.
if [[ -z "$NC_USER" || -z "$NC_APP_PASSWORD" ]]; then
  if [[ -t 0 ]]; then
    if [[ -z "$NC_USER" ]]; then
      read -rp "App password username${netrc_user:+ [$netrc_user]}: " NC_USER
      NC_USER="${NC_USER:-$netrc_user}"
    fi
    if [[ -z "$NC_APP_PASSWORD" ]]; then
      read -rsp "App password${netrc_password:+ [keep existing]}: " NC_APP_PASSWORD
      echo
      NC_APP_PASSWORD="${NC_APP_PASSWORD:-$netrc_password}"
    fi
  else
    NC_USER="${NC_USER:-$netrc_user}"
    NC_APP_PASSWORD="${NC_APP_PASSWORD:-$netrc_password}"
  fi
fi

if [[ -z "$NC_USER" || -z "$NC_APP_PASSWORD" ]]; then
  if [[ -t 0 ]]; then
    echo "ERROR: no username and app password given." >&2
    exit 1
  fi
  echo "Nextcloud sync not configured (no credentials for $NC_HOST in $NETRC) - skipping."
  exit 0
fi

# Named after the remote folder, so users find the same name on both sides.
LOCAL_DIR="$BASE/volumes/workspace/$(basename "$NC_REMOTE_PATH")"

sudo apt update
# The Recommends are desktop extras (keyring, GTK, gstreamer) - some of them
# D-Bus services - that a headless CLI sync never uses.
sudo apt install -y --no-install-recommends nextcloud-desktop-cmd

sudo mkdir -p "$LOCAL_DIR"
sudo chown "$PUID:$PGID" "$LOCAL_DIR"

# Credentials go into ~/.netrc, not the unit file, to keep them out of the
# process list and `systemctl cat`. Any previous entry for this host is
# replaced; entries for other hosts are kept.
tmp="$(mktemp)"
if sudo test -f "$NETRC"; then
  sudo cp -a "$NETRC" "$NETRC.bak.$(date +%s)"
  sudo awk -v host="$NC_HOST" '
    $1 == "machine" { skip = ($2 == host) }
    !skip
  ' "$NETRC" > "$tmp"
fi
printf 'machine %s\nlogin %s\npassword %s\n' "$NC_HOST" "$NC_USER" "$NC_APP_PASSWORD" >> "$tmp"
sudo install -m 600 -o "$SYNC_USER" -g "$(id -gn "$SYNC_USER")" "$tmp" "$NETRC"
rm -f "$tmp"

# systemd timer rather than cron: a oneshot service never runs twice at once,
# so a long first sync can't overlap with the next run, and output lands in
# the journal (journalctl -u nextcloud-sync) instead of /dev/null.
sudo tee "$UNIT" >/dev/null <<EOF
[Unit]
Description=Sync ${NC_REMOTE_PATH} from ${NC_HOST} into ${LOCAL_DIR}
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
User=${SYNC_USER}
Nice=10
IOSchedulingClass=idle
# Cap the upload chunk size. The client aims for ~60 s per chunk and scales
# up on a fast link, which makes the AcademicCloud nginx reject the request
# with 413 Request Entity Too Large, so files above ~1 GB never sync. 100 MB
# is what the server itself advertises as files.chunked_upload.max_size.
Environment=OWNCLOUD_CHUNK_SIZE=10485760
Environment=OWNCLOUD_MIN_CHUNK_SIZE=1048576
Environment=OWNCLOUD_MAX_CHUNK_SIZE=104857600
ExecStart=/usr/bin/nextcloudcmd -n --non-interactive --path "${NC_REMOTE_PATH}" "${LOCAL_DIR}" "${NC_URL}"
EOF

# OnUnitInactiveSec counts from the end of the previous run, so runs never
# queue up back to back.
sudo tee /etc/systemd/system/nextcloud-sync.timer >/dev/null <<'EOF'
[Unit]
Description=Periodic Nextcloud sync

[Timer]
OnBootSec=2min
OnUnitInactiveSec=15min

[Install]
WantedBy=timers.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now nextcloud-sync.timer

echo
echo "Nextcloud sync enabled: ${NC_URL}${NC_REMOTE_PATH} <-> ${LOCAL_DIR}"
echo "  Run now:  sudo systemctl start nextcloud-sync.service"
echo "  Logs:     journalctl -u nextcloud-sync -f"
echo "  Disable:  sudo systemctl disable --now nextcloud-sync.timer"
