<div align="center">
    <picture>
    <source media="(prefers-color-scheme: dark)" srcset="banner-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="banner-light.svg">
    <img alt="ITMOScript preview" src="banner-light.svg">
    </picture>
</div>

> [Русская версия](README_RU.md)

[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-16-4169E1?logo=postgresql&logoColor=white)](https://www.postgresql.org/)
[![Patroni](https://img.shields.io/badge/Patroni-HA-008000?logoColor=white)](https://patroni.readthedocs.io/)
[![Liquibase](https://img.shields.io/badge/Liquibase-migrations-orange?logo=liquibase&logoColor=white)](https://www.liquibase.org/)
[![Docker](https://img.shields.io/badge/Docker-Compose-2496ED?logo=docker&logoColor=white)](https://docs.docker.com/compose/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

A production-grade PostgreSQL database infrastructure for a user-generated content event management platform. Features a high-availability cluster, automated failover, schema migrations, observability stack, and load-tested query optimization.

## Overview

The platform covers the full lifecycle of user-organized events: from submission and moderation to ticketing, budgeting, and post-event reviews. The database schema models 18 entities across 7 functional domains.

**Domain model at a glance:**

| Domain | Tables | Description |
|--------|--------|-------------|
| Users & Roles | `users`, `roles` | Accounts with role-based access (User / Moderator / Admin) |
| Venues | `cities`, `venues`, `venue_halls` | Hierarchical location structure down to individual halls |
| Equipment | `equipment_types`, `venue_equipment`, `event_equipment_reservations` | Per-venue inventory with conflict-free time-based reservations |
| Events | `events`, `event_categories`, `event_status_logs`, `event_files` | Full event lifecycle with immutable audit log |
| Content | `tags`, `event_tags` | Many-to-many tagging for discoverability |
| Finance | `budget_items`, `budget_categories` | Line-item budgets with planned vs. actual amounts |
| Engagement | `tickets`, `reviews` | Digital tickets (issued → confirmed → used) and post-event feedback |

Schema is designed to 3NF. See [`schema.dbml`](schema.dbml) for the full entity-relationship model.

## Infrastructure

```mermaid
graph TD
  subgraph DCS["DB cluster"]
    etcd["etcd (DCS)"]
    patroni1["patroni1 (node1)"]
    patroni2["patroni2 (node2)"]
    haproxy["haproxy (5433)"]
    etcd --> patroni1
    etcd --> patroni2
    patroni1 --> haproxy
    patroni2 --> haproxy
  end

  subgraph SETUP["Data setup"]
    migrations["migrations (liquibase)"]
    seeder["seeder"]
    haproxy --> migrations
    migrations --> seeder
  end

  subgraph MON["Monitoring"]
    pgexp["postgres_exporter"]
    prometheus["prometheus"]
    grafana["grafana"]
    haproxy --> pgexp
    migrations --> pgexp
    pgexp --> prometheus
    prometheus --> grafana
  end

  subgraph BAK["Backups"]
    minio["minio"]
    createbucket["create-bucket"]
    backup["backup"]
    backupexp["backup-exporter"]
    minio --> createbucket
    haproxy --> backup
    createbucket --> backup
    minio --> backupexp
  end

  subgraph LOAD["Load testing"]
    workload["workload (8000)"]
    k6["k6 (profile: load-test)"]
    haproxy --> workload
    seeder --> workload
    workload --> k6
  end
```

| Component | Purpose | Version |
|-----------|---------|---------|
| **PostgreSQL** | Database engine | 16 |
| **Patroni** | HA orchestration & automated failover | 2.x |
| **etcd** | Distributed consensus (DCS) | 3.5.9 |
| **HAProxy** | Connection routing (primary/replica) | 2.7 |
| **Liquibase** | Version-controlled schema migrations | latest |
| **Prometheus** | Metrics collection | 2.50.0 |
| **Grafana** | Dashboards (PostgreSQL + query performance) | 10.4.2 |
| **MinIO** | Object storage for `pg_dump` backups | latest |
| **k6** | Load testing | latest |

## Getting Started

```bash
cp .env.example .env
docker compose up -d
```

The startup sequence:
1. etcd cluster initializes
2. Patroni nodes start; one is elected primary
3. Liquibase applies 12 migrations in order
4. Seeder populates reference data and sample records

### Service endpoints

| Service | URL |
|---------|-----|
| PostgreSQL (via HAProxy) | `localhost:5433` |
| HAProxy stats | `localhost:7000` |
| Grafana | `localhost:3000` |
| Prometheus | `localhost:9090` |
| MinIO console | `localhost:9001` |

Default credentials are in `.env.example`.

## Migrations

12 Liquibase changesets applied in sequence:

```
001 — reference data (roles, cities, equipment types, tags, categories)
002 — users
003 — venues & halls
004 — events, equipment reservations, files, status lifecycle
005 — tickets & reviews
006 — budget items
007 — event participants
008 — max attendees constraint
009 — average rating computation
010 — indexes
011 — time-based partitioning for event_status_logs
012 — materialized views (ratings, revenue aggregates)
```

## Key Design Decisions

**Equipment conflict detection** — `event_equipment_reservations` stores time ranges and links to both the event and the equipment unit. Overlapping reservations for the same item are rejected at the database level.

**Immutable status audit** — `event_status_logs` records every status transition with the acting user ID and timestamp. Rows are never updated.

**Partitioned logs** — `event_status_logs` is range-partitioned by month to keep query performance stable as the table grows.

**Materialized views** — pre-computed aggregates (average rating per event, revenue by category) are refreshed on demand and exposed for OLAP queries.

## Observability

Two Grafana dashboards are provisioned automatically:

- **PostgreSQL overview** — connections, cache hit rate, table/index sizes
- **Query performance** — top queries by total time (via `pg_stat_statements`), explain plan results

Profiling data from three optimization iterations is stored in [`profiling/`](profiling/).

## Backup

`pg_dump` runs on a cron schedule (default: 02:00 daily), uploads compressed dumps to MinIO, and retains the last 7 backups.

```bash
docker compose run --rm backup-exporter
```

## Load Testing

```bash
docker compose run --rm k6 run /scripts/k6_script.js
```

Results are logged to [`profiling/`](profiling/).
