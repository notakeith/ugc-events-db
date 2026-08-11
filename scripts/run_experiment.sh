#!/usr/bin/env bash

set -euo pipefail

cd "$(dirname "$0")/.."

if [ ! -f .env ]; then
    echo "No .env found. Copy .env.example and set SEED_COUNT first." >&2
    exit 1
fi

# shellcheck disable=SC1091
set -a; source .env; set +a

SEED_COUNT="${SEED_COUNT:?SEED_COUNT must be set in .env}"
REPEATS="${REPEATS:-3}"

PHASES=(
  "01-baseline|006|live|reference schema, no optimizations"
  "02-schema|009|live|+ event_participants, max_attendees, average_rating; heavier read query"
  "03-indexed|010|live|+ indexes only"
  "04-partitioned|011|live|+ monthly partitioning of event_status_logs"
  "05-matview|013|mv|OLAP reads served from materialized views"
)

run_phase() {
    local name=$1 changesets=$2 olap_source=$3 description=$4

    echo
    echo "==============================================================="
    echo " Phase $name"
    echo " $description"
    echo " changesets=$changesets  seed_count=$SEED_COUNT  olap=$olap_source"
    echo "==============================================================="

    docker compose down -v --remove-orphans >/dev/null 2>&1 || true

    MIGRATION_VERSION="$changesets" SEED_COUNT="$SEED_COUNT" \
        docker compose up -d

    echo "Waiting for the workload service..."
    local waited=0
    until curl -fs http://localhost:8000/health >/dev/null 2>&1; do
        sleep 5
        waited=$((waited + 5))
        if [ "$waited" -gt 600 ]; then
            echo "workload service did not become healthy within 10 minutes" >&2
            exit 1
        fi
    done

    echo "Schema detected by the workload service:"
    curl -fs http://localhost:8000/meta/schema || true
    echo
    echo "Dataset:"
    curl -fs http://localhost:8000/meta/db-stats || true
    echo

    if [ "$olap_source" = "mv" ]; then
        echo "Refreshing materialized views and recording the cost..."
        curl -fs -X POST "http://localhost:8000/admin/refresh-analytics?concurrently=false" || true
        echo
    fi

    mkdir -p "profiling/$name"

    for run in $(seq 1 "$REPEATS"); do
        local tag="$name/run-$run"
        mkdir -p "profiling/$tag"

        echo "--- repetition $run of $REPEATS ---"

        SEED_COUNT="$SEED_COUNT" scripts/collect_profiling.sh reset

        PROFILE_TAG="$tag" OLAP_SOURCE="$olap_source" \
            docker compose --profile load-test run --rm \
            -e PROFILE_TAG="$tag" \
            -e OLAP_SOURCE="$olap_source" \
            k6 run /scripts/k6_script.js || true

        SEED_COUNT="$SEED_COUNT" scripts/collect_profiling.sh collect "profiling/$tag"
    done

    echo "Phase $name complete -> profiling/$name/"
}

if [ $# -gt 0 ]; then
    for entry in "${PHASES[@]}"; do
        IFS='|' read -r name changesets olap description <<< "$entry"
        if [ "$name" = "$1" ]; then
            run_phase "$name" "$changesets" "$olap" "$description"
            exit 0
        fi
    done
    echo "Unknown phase: $1" >&2
    printf 'Available: %s\n' "$(printf '%s ' "${PHASES[@]%%|*}")" >&2
    exit 1
fi

for entry in "${PHASES[@]}"; do
    IFS='|' read -r name changesets olap description <<< "$entry"
    run_phase "$name" "$changesets" "$olap" "$description"
done

echo
echo "All phases complete. Aggregate with:"
echo "  scripts/summarize_profiling.py profiling > profiling/results.md"
