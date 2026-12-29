#!/usr/bin/env bash
# ocserv + RADIUS installer.
#
# Usage:
#   sudo bash -c "$(curl -fsSL https://raw.githubusercontent.com/mohammadmostafavi/ocserv-radius/main/install.sh)" @ install
#   sudo bash -c "$(curl -fsSL https://raw.githubusercontent.com/mohammadmostafavi/ocserv-radius/main/install.sh)" @ uninstall
#
# install   download the project, ask for the RADIUS settings, write .env and start
#           the service. Run it again to update: current answers become the defaults.
# uninstall stop the service and delete the install directory (including .env and certs).
#
# Environment overrides: INSTALL_DIR (default /opt/ocserv-radius), BRANCH (default main).
set -euo pipefail

REPO="mohammadmostafavi/ocserv-radius"
BRANCH="${BRANCH:-main}"
INSTALL_DIR="${INSTALL_DIR:-/opt/ocserv-radius}"
TARBALL_URL="${TARBALL_URL:-https://github.com/$REPO/archive/refs/heads/$BRANCH.tar.gz}"

red()   { printf '\033[31m%s\033[0m\n' "$*" >&2; }
green() { printf '\033[32m%s\033[0m\n' "$*"; }
die()   { red "Error: $*"; exit 1; }

check_docker() {
  if ! command -v docker >/dev/null 2>&1; then
    red "Docker is not installed."
    cat >&2 <<'EOF'
Install Docker first, then run this script again:
  https://docs.docker.com/engine/install/
On most Linux distributions this works:
  curl -fsSL https://get.docker.com | sudo sh
EOF
    exit 1
  fi
  docker compose version >/dev/null 2>&1 ||
    die "The Docker Compose plugin is missing. Install it: https://docs.docker.com/compose/install/linux/"
  docker info >/dev/null 2>&1 ||
    die "Cannot reach the Docker daemon. Make sure Docker is running and run this script with sudo."
}

# ask VAR "Prompt" DEFAULT KIND   (KIND: text | secret | port)
# Values are written into .env inside single quotes and passed to radcli
# whitespace-separated, so quotes, backslashes and whitespace are rejected.
ask() {
  local var=$1 prompt=$2 def=$3 kind=$4 val
  while :; do
    if [ "$kind" = secret ]; then
      read -rs -p "$prompt${def:+ [press Enter to keep current]}: " val; echo
    else
      read -r -p "$prompt${def:+ [$def]}: " val
    fi
    val=${val:-$def}
    if [ -z "$val" ]; then
      red "  A value is required."
    elif [[ ! $val =~ ^[^[:space:]\'\"\\]+$ ]]; then
      red "  Spaces, quotes and backslashes are not allowed."
    elif [ "$kind" = port ] && { [[ ! $val =~ ^[0-9]+$ ]] || [ "$val" -lt 1 ] || [ "$val" -gt 65535 ]; }; then
      red "  Enter a port number between 1 and 65535."
    else
      printf -v "$var" '%s' "$val"
      return
    fi
  done
}

install() {
  check_docker

  mkdir -p "$INSTALL_DIR" 2>/dev/null || die "Cannot create $INSTALL_DIR. Run this script with sudo."
  echo "Downloading $REPO ($BRANCH) to $INSTALL_DIR ..."
  curl -fsSL "$TARBALL_URL" | tar -xz --strip-components=1 -C "$INSTALL_DIR" ||
    die "Download failed: $TARBALL_URL"
  cd "$INSTALL_DIR"

  # Current settings become the defaults on re-run.
  if [ -f .env ]; then
    echo "Found existing configuration; press Enter to keep each value."
    set -a; . ./.env; set +a
  fi

  echo
  ask RADIUS_SERVER         "RADIUS server address"        "${RADIUS_SERVER:-}"            text
  ask RADIUS_SECRET         "RADIUS shared secret"         "${RADIUS_SECRET:-}"            secret
  ask RADIUS_AUTH_PORT      "RADIUS authentication port"   "${RADIUS_AUTH_PORT:-1812}"     port
  ask RADIUS_ACCT_PORT      "RADIUS accounting port"       "${RADIUS_ACCT_PORT:-1813}"     port
  ask RADIUS_NAS_IDENTIFIER "NAS-Identifier"               "${RADIUS_NAS_IDENTIFIER:-ocserv}" text
  ask VPN_DOMAIN            "VPN domain or public IP"      "${VPN_DOMAIN:-vpn.example.com}" text
  ask VPN_PORT              "VPN port (TCP and UDP)"       "${VPN_PORT:-443}"              port

  (
    umask 077
    cat > .env <<EOF
RADIUS_SERVER='$RADIUS_SERVER'
RADIUS_SECRET='$RADIUS_SECRET'
RADIUS_AUTH_PORT=$RADIUS_AUTH_PORT
RADIUS_ACCT_PORT=$RADIUS_ACCT_PORT
RADIUS_NAS_IDENTIFIER='$RADIUS_NAS_IDENTIFIER'
RADIUS_TIMEOUT=${RADIUS_TIMEOUT:-10}
RADIUS_RETRIES=${RADIUS_RETRIES:-3}
RADIUS_REQUIRE_MESSAGE_AUTHENTICATOR=${RADIUS_REQUIRE_MESSAGE_AUTHENTICATOR:-yes}
VPN_DOMAIN='$VPN_DOMAIN'
VPN_PORT=$VPN_PORT
EOF
  )
  green "Saved $INSTALL_DIR/.env"

  echo "Building and starting the service (the first build takes a few minutes) ..."
  docker compose up -d --build

  # The entrypoint creates a self-signed certificate on first start.
  local i
  for i in $(seq 1 30); do
    [ -f certs/server-cert.pem ] && [ -n "$(docker compose ps -q --status running ocserv)" ] && break
    sleep 1
  done
  if [ -z "$(docker compose ps -q --status running ocserv)" ]; then
    docker compose logs --tail 30 ocserv >&2 || true
    die "The ocserv container is not running. See the logs above."
  fi

  local pin
  pin=$(docker compose exec -T ocserv sh -c 'openssl x509 -in /etc/ocserv/certs/server-cert.pem -pubkey -noout |
    openssl pkey -pubin -outform der | openssl dgst -sha256 -binary | base64' 2>/dev/null) || pin=""

  local addr=$VPN_DOMAIN
  [ "$VPN_PORT" = 443 ] || addr="$VPN_DOMAIN:$VPN_PORT"

  echo
  green "ocserv is running."
  cat <<EOF

  Server address : $addr
  Certificate pin: pin-sha256:${pin:-unknown}
  Install dir    : $INSTALL_DIR

Connect with OpenConnect (the pin is needed while you use the self-signed certificate):
  sudo openconnect --servercert pin-sha256:${pin:-unknown} $addr

Useful commands (run in $INSTALL_DIR):
  docker compose logs -f ocserv                # logs
  docker compose exec ocserv occtl show users  # connected users

Make sure the RADIUS server accepts this host as a client with the same shared secret.
EOF
}

uninstall() {
  [ -d "$INSTALL_DIR" ] || die "$INSTALL_DIR does not exist; nothing to uninstall."
  local answer
  read -r -p "This stops ocserv and deletes $INSTALL_DIR, including .env and certificates. Continue? [y/N]: " answer
  [[ $answer =~ ^[Yy]$ ]] || { echo "Cancelled."; exit 0; }
  if command -v docker >/dev/null 2>&1 && [ -f "$INSTALL_DIR/docker-compose.yml" ]; then
    # certs/ is written by the container as root; delete it from inside so a
    # non-root user in the docker group can remove the directory afterwards.
    (cd "$INSTALL_DIR" &&
      docker compose run --rm --no-deps -T --entrypoint sh ocserv -c 'rm -rf /etc/ocserv/certs/*' >/dev/null 2>&1;
      docker compose down --rmi local) || red "docker compose down failed; continuing."
  fi
  rm -rf "$INSTALL_DIR"
  green "ocserv removed."
}

case "${1:-install}" in
  install)   install ;;
  uninstall) uninstall ;;
  *) echo "Usage: install.sh [install|uninstall]" >&2; exit 1 ;;
esac
