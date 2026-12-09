#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

STAGE="${STAGE:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/wrapper-game-session}"
REGION="${AWS_REGION:-us-west-2}"
LOCATION="${LOCATION:-custom-gh-ci}"
WRAPPER=amazon-gamelift-servers-game-server-wrapper

case "${1:-}" in
build)
  make build
  mkdir -p "$STAGE"
  cp "out/$(go env GOOS)/$(go env GOARCH)/gamelift-servers-anywhere/$WRAPPER" "$STAGE/"
  cp ci/sample-server.sh "$STAGE/sample-server.sh"
  chmod +x "$STAGE/sample-server.sh"
  cat > "$STAGE/config.yaml" <<EOF
log-config:
  wrapper-log-level: info

anywhere:
  provider: aws-profile
  profile: default
  compute-name: pending
  service-sdk-endpoint: wss://pending
  auth-token: pending
  location-arn: arn:aws:gamelift:${REGION}:000000000000:location/${LOCATION}
  fleet-arn: arn:aws:gamelift:${REGION}:000000000000:fleet/fleet-00000000-0000-0000-0000-000000000000
  ipv4: 203.0.113.1

ports:
  gamePort: 37016

game-server-details:
  executable-file-path: ${STAGE}/sample-server.sh
EOF
  ;;
run)
  : "${FLEET_ID:?FLEET_ID is required}" \
    "${HOST_ID:?HOST_ID is required}" \
    "${WS_URL:?WS_URL is required}" \
    "${AUTH_TOKEN:?AUTH_TOKEN is required}"
  cd "$STAGE"
  GAMELIFT_SDK_FLEET_ID="$FLEET_ID" \
  GAMELIFT_SDK_HOST_ID="$HOST_ID" \
  GAMELIFT_SDK_WEBSOCKET_URL="$WS_URL" \
  GAMELIFT_SDK_AUTH_TOKEN="$AUTH_TOKEN" \
    timeout 600 "./$WRAPPER"
  ;;
*)
  echo "usage: ci/integ-test.sh build|run" >&2
  exit 2
  ;;
esac