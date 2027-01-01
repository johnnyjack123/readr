#!/usr/bin/env bash
# Starts a server image the way docker-compose.yml runs it (no extra rights,
# memory and process limits) on a data folder Docker created as root, and checks
# that the server takes the folder over, keeps its files private, answers with
# security headers, stops when asked and starts again on its own files.
#
#   image-start-test.sh <image> <expected release>
set -euo pipefail
# Output is captured before it is searched: with pipefail, `cmd | grep -q` fails
# at random when grep stops reading early and cmd gets SIGPIPE.

image="$1"
release="$2"
name=readr-start-test
data="$RUNNER_TEMP/data"
sudo mkdir -p "$data"
trap 'docker logs "$name" 2>&1 | tail -50 || true' EXIT

start() {
  docker run -d --name "$name" -p 8080:8080 -v "$data:/data" \
    --security-opt no-new-privileges:true --cap-drop ALL \
    --cap-add CHOWN --cap-add DAC_READ_SEARCH --cap-add KILL --cap-add SETGID --cap-add SETUID \
    --memory 2g --pids-limit 512 "$image" > /dev/null
  for _ in $(seq 60); do
    curl -fsS http://127.0.0.1:8080/api/health > /dev/null && return 0
    sleep 2
  done
  echo "::error::The server did not become healthy"
  return 1
}

start
health=$(curl -fsS http://127.0.0.1:8080/api/health)
grep -q "\"release\":\"$release\"" <<< "$health"
# The first start creates an admin and logs its password.
logs=$(docker logs "$name" 2>&1)
grep -q 'created the admin account' <<< "$logs"
users=$(docker exec "$name" readr-admin user list)
grep -q admin <<< "$users"
# Never as root, and private to the server user.
test "$(sudo stat -c %u:%g "$data/readr.db")" = 1000:1000
test -z "$(sudo find "$data" -user 0)"
test "$(sudo stat -c %a "$data/readr.db")" = 600
page=$(curl -fsSI http://127.0.0.1:8080/)
grep -qi '^x-content-type-options: nosniff' <<< "$page"

# tini needs KILL to pass the stop signal to the server user; without it Docker
# waits out the timeout and kills the server mid-write.
began=$(date +%s)
docker stop -t 30 "$name" > /dev/null
test $(( $(date +%s) - began )) -lt 20
test "$(docker inspect -f '{{.State.ExitCode}}' "$name")" = 0
logs=$(docker logs "$name" 2>&1)
grep -q 'Shutting down' <<< "$logs"
docker rm "$name" > /dev/null

# A second start walks the folders the first one made private.
start
logs=$(docker logs "$name" 2>&1)
if grep -q 'could not give' <<< "$logs"; then
  echo "::error::The entrypoint could not walk the data folder on the second start"
  exit 1
fi
docker stop "$name" > /dev/null
trap - EXIT
