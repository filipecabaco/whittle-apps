#!/bin/sh
# Installs whittle-apps: the whittle-apps command, which makes micro apps on
# Whittle's models, and the Raycast extension.
#
#   curl -fsSL https://filipecabaco.github.io/whittle-apps/install.sh | sh
#
# It checks that Whittle and Raycast are on this Mac (and offers to install
# Whittle if it isn't), downloads the latest release from GitHub, checks each
# file against the SHA-256 published with it, puts whittle-apps next to
# whittle, the extension in ~/.local/share/whittle-apps/raycast, and has
# Raycast import it. Raycast asks before it does. Run it again to update. No
# sudo, no Node, no npm, no Elixir, and your shell's files are left alone.
#
# WHITTLE_APPS_VERSION=v0.1.N picks a release, WHITTLE_APPS_HOME=DIR keeps it in
# DIR/raycast, WHITTLE_APPS_DOWNLOAD=URL downloads from somewhere else, such as
# a mirror, and WHITTLE_PREFIX=DIR is where Whittle is, as for its installer.
set -eu

fail() { echo "$1" >&2; exit 1; }

if [ "$(uname -s)" != Darwin ] || [ "$(uname -m)" != arm64 ]; then
  if [ "$(uname -s)" = Darwin ] && [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = 1 ]; then
    fail "This shell runs under Rosetta. Open a terminal that doesn't, and try again."
  fi
  fail "Whittle runs on Macs with Apple silicon only. This is $(uname -s) on $(uname -m)."
fi

# Raycast first: without it there's nothing to install into.
if [ ! -d /Applications/Raycast.app ] && [ ! -d "$HOME/Applications/Raycast.app" ]; then
  fail "Raycast isn't installed. Get it from https://www.raycast.com, open it once, then run this again."
fi

# Piped from curl, the script's input isn't the keyboard, so questions are asked on the terminal.
asked() {
  (: </dev/tty) 2>/dev/null || return 1
  printf '%s [y/N] ' "$1" >/dev/tty
  read -r answer </dev/tty || return 1
  case $answer in [yY]*) return 0 ;; *) return 1 ;; esac
}

# The extension runs `whittle` from ~/.local/bin, as Whittle's installer puts it there.
whittle=${WHITTLE_PREFIX:-$HOME/.local}/bin/whittle
if [ ! -x "$whittle" ]; then
  echo "Whittle isn't installed. The extension needs it: it's what answers."
  if asked "Install Whittle now, from https://filipecabaco.github.io/whittle/install.sh?"; then
    curl -fsSL https://filipecabaco.github.io/whittle/install.sh | sh || fail "Whittle didn't install."
  else
    fail "Install it first: curl -fsSL https://filipecabaco.github.io/whittle/install.sh | sh"
  fi
  [ -x "$whittle" ] || fail "Whittle isn't at $whittle. Set WHITTLE_PREFIX to where it is."
fi

case $("$whittle" list --json 2>/dev/null || true) in
  \[*) echo "ok: Whittle answers ($("$whittle" version 2>/dev/null || echo "unknown version"))" ;;
  *) fail "Whittle didn't answer, or it's too old for the extension. Update it: curl -fsSL https://filipecabaco.github.io/whittle/install.sh | sh" ;;
esac

if [ -n "${WHITTLE_APPS_VERSION:-}" ]; then
  from=https://github.com/filipecabaco/whittle-apps/releases/download/$WHITTLE_APPS_VERSION
else
  from=https://github.com/filipecabaco/whittle-apps/releases/latest/download
fi
from=${WHITTLE_APPS_DOWNLOAD:-$from}
home=${WHITTLE_APPS_HOME:-$HOME/.local/share/whittle-apps}
dest=$home/raycast
bin=$(dirname "$whittle")

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Downloads one file of the release into $tmp, checked against the SHA-256 published with it.
fetch() {
  echo "Downloading $from/$1"
  curl -fsSL -o "$tmp/$1" "$from/$1" || fail "Couldn't download $1."
  curl -fsSL -o "$tmp/$1.sha256" "$from/$1.sha256" || fail "Couldn't download the SHA-256 of $1."
  want=$(cut -d ' ' -f 1 <"$tmp/$1.sha256")
  got=$(shasum -a 256 "$tmp/$1" | cut -d ' ' -f 1)
  [ "$want" = "$got" ] || fail "The SHA-256 of $1 doesn't match the one published with it, so nothing was installed."
}

# The whittle-apps command. It goes next to whittle.
fetch whittle-apps-aarch64-darwin
chmod 755 "$tmp/whittle-apps-aarch64-darwin"
"$tmp/whittle-apps-aarch64-darwin" version >/dev/null 2>&1 || fail "whittle-apps didn't start on this Mac, so it wasn't installed."

name="whittle-raycast.tar.gz"
fetch "$name"

mv "$tmp/whittle-apps-aarch64-darwin" "$bin/whittle-apps"
echo "Installed $bin/whittle-apps ($("$bin/whittle-apps" version))"

# Micro apps were whittle-micro before. If it's here, it now passes what it's
# given to whittle-apps micro, so scripts that use it keep working.
if [ -e "$bin/whittle-micro" ]; then
  cat >"$bin/whittle-micro" <<SHIM
#!/bin/sh
# whittle-micro is now whittle-apps micro. Installed by whittle-apps' installer.
exec "$bin/whittle-apps" micro "\$@"
SHIM
  chmod 755 "$bin/whittle-micro"
  echo "whittle-micro is now whittle-apps micro; the old name still works."
fi

mkdir -p "$tmp/raycast"
tar -xzf "$tmp/$name" -C "$tmp/raycast"
[ -f "$tmp/raycast/package.json" ] || fail "The download has no package.json, so it wasn't installed."

# Replaced whole, so a file a newer release dropped doesn't linger.
mkdir -p "$home"
rm -rf "$dest"
mv "$tmp/raycast" "$dest"
echo "Installed the extension in $dest"
echo

# whittle-apps has Raycast import it, and says what to do if nothing opens.
# It can only see ~/.local/share/whittle-apps; elsewhere, this says what to do.
WHITTLE_APPS_HOME="$home" "$bin/whittle-apps" raycast 2>/dev/null || cat <<EOT
Run Import Extension in Raycast and choose:
  $dest
EOT

cat <<EOT

To make a micro app, run Micro Apps in Raycast, or:
  whittle-apps micro make "which docker containers are running"
To see what's installed: whittle-apps status
EOT
