#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

out=${1:?usage: ci/ec2-build.sh <zip path>}
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT

make build
cp out/linux/amd64/gamelift-servers-managed-ec2/amazon-gamelift-servers-game-server-wrapper "$stage/"
cp ci/sample-server.sh "$stage/sample-server.sh"
chmod +x "$stage/sample-server.sh"
cat > "$stage/config.yaml" <<'EOF'
log-config:
  wrapper-log-level: info

ports:
  gamePort: 37016

game-server-details:
  executable-file-path: ./sample-server.sh
EOF

rm -f "$out"
(cd "$stage" && zip -qr "$out" .)
