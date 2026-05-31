#!/bin/bash

set -e

echo "=== Running Baseline Profiling (Point 1) ==="

if [ ! -f .env ]; then
    echo "Creating .env from .env.example"
    cp .env.example .env
    echo "Please edit .env file with your configuration"
    exit 1
fi

echo "Cleaning up existing containers..."
docker-compose down -v

echo "Starting infrastructure..."
docker-compose up -d

echo "Waiting for services to be ready..."
sleep 30

echo "Checking workload service..."
until curl -f http://localhost:8000/health > /dev/null 2>&1; do
    echo "Waiting for workload service..."
    sleep 5
done

echo "All services ready!"

echo "Running k6 load test..."
docker-compose --profile load-test up k6

echo "run scripts/collect_profiling.sh profiling/{}"

echo "=== Baseline profiling complete! ==="