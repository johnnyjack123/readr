#!/bin/sh
# Runs a command as READR_UID:READR_GID (default 1000:1000, the image's "node" user).
#
# Started as root, the default, it first gives DATA_DIR to that user. Docker
# creates a missing bind-mount folder as root, and NAS or Portainer setups
# often leave it owned by someone else; a server that cannot write there fails
# with "unable to open database file". Started with `user:` in the compose
# file, it cannot change owners and leaves the check to the server.
set -eu

# The database, the keys and the library are the server's alone.
umask 077

uid="${READR_UID:-1000}"
gid="${READR_GID:-1000}"
data="${DATA_DIR:-/data}"

if [ "$(id -u)" != 0 ]; then
  exec "$@"
fi

mkdir -p "$data"
# Only what is not owned yet, so a large library does not slow every start.
if ! find "$data" \( ! -user "$uid" -o ! -group "$gid" \) -exec chown -h "$uid:$gid" {} + 2>/dev/null; then
  echo "readr: could not give $data to $uid:$gid (read-only or network share?)" >&2
fi

# Calibre keeps its settings under $HOME; root's home is not writable after the switch.
home="$(getent passwd "$uid" | cut -d: -f6)"
if [ -z "$home" ] || [ "$(stat -c %u "$home" 2>/dev/null)" != "$uid" ]; then
  home=/tmp
fi
export HOME="$home"

# --no-new-privs: nothing the server starts can gain rights again (setuid files).
exec setpriv --reuid="$uid" --regid="$gid" --clear-groups --no-new-privs -- "$@"
