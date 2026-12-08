#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

make build
go -C src vet ./...
go -C src test -count=1 ./...