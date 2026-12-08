#!/usr/bin/env bash
set -euo pipefail

: "${FLEET_ID:?FLEET_ID is required}"
: "${RUN_ID:?RUN_ID is required}"
export AWS_REGION="${AWS_REGION:-us-west-2}"
LOCATION="${LOCATION:-custom-gh-ci}"
COMPUTE_NAME="${COMPUTE_NAME:-gh-$RUN_ID}"
DIR="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"

case "${1:-}" in
token)
  [ -f "$DIR/a/pub.pem" ] || { echo "missing $DIR/a/pub.pem" >&2; exit 1; }

  ws=""
  for i in $(seq 10); do
    if ws=$(aws gamelift register-compute \
      --compute-name "$COMPUTE_NAME" \
      --fleet-id "$FLEET_ID" \
      --location "$LOCATION" \
      --ip-address 203.0.113.1 \
      --query Compute.GameLiftServiceSdkEndpoint --output text 2> "$DIR/register.err"); then
      break
    fi
    cat "$DIR/register.err"
    grep -q NotReadyException "$DIR/register.err" || exit 1
    [ "$i" = 10 ] && exit 1
    sleep 25
  done

  mkdir -p "$DIR/b"
  [ -n "$ws" ] || { echo "register-compute returned an empty endpoint" >&2; exit 1; }
  jq -n --arg host_id "$COMPUTE_NAME" --arg ws_url "$ws" \
    '{host_id: $host_id, ws_url: $ws_url}' > "$DIR/b/meta.json"
  {
    printf '%s\n' "$FLEET_ID"
    aws gamelift get-compute-auth-token \
      --fleet-id "$FLEET_ID" \
      --compute-name "$COMPUTE_NAME" \
      --query AuthToken --output text
  } | openssl pkeyutl -encrypt -pubin -inkey "$DIR/a/pub.pem" \
        -pkeyopt rsa_padding_mode:oaep -pkeyopt rsa_oaep_md:sha256 \
        -out "$DIR/b/payload.enc"
  ;;

drive)
  for i in $(seq 60); do
    st=$(aws gamelift describe-compute \
      --fleet-id "$FLEET_ID" --compute-name "$COMPUTE_NAME" \
      --query Compute.ComputeStatus --output text 2>/dev/null || true)
    echo "compute status: ${st:-not found}"
    [ "${st^^}" = ACTIVE ] && break
    [ "$i" = 60 ] && exit 1
    sleep 10
  done

  id=""
  for i in $(seq 30); do
    if id=$(aws gamelift create-game-session \
      --fleet-id "$FLEET_ID" \
      --location "$LOCATION" \
      --maximum-player-session-count 1 \
      --game-properties "Key=ghRun,Value=$RUN_ID" \
      --query GameSession.GameSessionId --output text); then
      break
    fi
    [ "$i" = 30 ] && { echo "CreateGameSession still failing: server never became ready" >&2; exit 1; }
    echo "CreateGameSession failed (try $i of 30), retrying in 10s"
    sleep 10
  done
  [ -n "$id" ] || { echo "CreateGameSession returned an empty id" >&2; exit 1; }
  if [ -n "${GITHUB_ENV:-}" ]; then
    echo "GAME_SESSION_ID=$id" >> "$GITHUB_ENV"
  fi

  for i in $(seq 60); do
    st=$(aws gamelift describe-game-sessions \
      --game-session-id "$id" --query 'GameSessions[0].Status' --output text)
    echo "session status: $st"
    [ "$st" = ACTIVE ] && break
    [ "$i" = 60 ] && exit 1
    sleep 5
  done

  got=$(aws gamelift describe-game-sessions \
    --game-session-id "$id" --query 'GameSessions[0].ComputeName' --output text)
  [ "$got" = "$COMPUTE_NAME" ] || {
    echo "session landed on compute $got, not on $COMPUTE_NAME" >&2
    exit 1
  }

  for i in $(seq 30); do
    st=$(aws gamelift describe-game-sessions \
      --game-session-id "$id" --query 'GameSessions[0].Status' --output text)
    echo "session status: $st"
    [ "$st" = TERMINATED ] && exit 0
    sleep 10
  done
  exit 1
  ;;

cleanup)
  if [ -n "${GAME_SESSION_ID:-}" ]; then
    aws gamelift terminate-game-session \
      --game-session-id "$GAME_SESSION_ID" \
      --termination-mode TRIGGER_ON_PROCESS_TERMINATE \
      || echo "::warning::could not terminate game session $GAME_SESSION_ID"
  fi
  aws gamelift deregister-compute \
    --fleet-id "$FLEET_ID" --compute-name "$COMPUTE_NAME" \
    || echo "::warning::could not deregister compute $COMPUTE_NAME"
  ;;

*)
  echo "usage: ci/setup-resources.sh token|drive|cleanup" >&2
  exit 2
  ;;
esac