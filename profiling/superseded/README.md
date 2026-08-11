# Superseded runs

These are the original three profiling iterations. They are kept because the
mistakes in them are the reason the current methodology looks the way it does,
and deleting them would hide that. **None of the numbers in these directories
should be cited.**

## Why they are invalid

**The data itself was degenerate.** Every seed script filled foreign keys from
an uncorrelated scalar subquery - `(SELECT id FROM events ORDER BY random()
LIMIT 1)` in the target list. PostgreSQL turns that into an InitPlan and
evaluates it once per statement, so all 30 x SEED_COUNT tickets belonged to a
single event and a single user, every budget item to one event in one category,
and every venue to one city. Per-event ticket counts were zero everywhere but
one row, index selectivity on `tickets(event_id)` was meaningless, and the OLAP
`GROUP BY` collapsed to one group. The reported 944 scans of
`idx_tickets_event_id` against 152,084 of `events_pkey` is what that looks like
from the outside. No conclusion about indexes or query plans survives this,
independently of everything below.

**Three variables changed at once.** Between run 1 and run 2, `SEED_COUNT` went
from 30 to 500, three tables and a nullable column were added, and the
`/oltp/event-details` query gained a subquery. Between run 2 and run 3 the data
kept growing - `event_participants` by 183%, `events` by 161% - while indexes,
partitioning and materialized views were introduced together. A change in the
numbers has at least three candidate causes at every step, so it supports no
conclusion about any of them.

**The baseline had an 84.27% failure rate.** k6 drew event ids from a hardcoded
range of 1..10000 while the database held 300 events, so most requests targeted
rows that did not exist. The reported 12.66 ms average is mostly the cost of a
not-found response, not the cost of the query. It is not a baseline for
anything.

**Throughput was fixed by the script, not the system.** The closed-loop
configuration - 10 VUs with a 1-3 second sleep - caps the arrival rate at
roughly 5 rps no matter how the database performs. All three runs reported
4.14-4.20 rps. That agreement was arithmetic, not a finding.

**The working set fit entirely in `shared_buffers`.** Total data was about 30 MB
against a default 128 MB cache, and the cache hit ratio was 100%. There were no
disk reads to eliminate, so indexes and partitioning could not have shown an
I/O effect at that scale. Their absence of effect was a property of the test
rig.

**Two of the optimizations were not connected.** Every partition covered
2024-01 to 2025-06 while all rows carried `created_at = NOW()`, so 100% of rows
landed in the default partition. The materialized views were created but no
endpoint ever read them. Both were reported on as though they had been
exercised.

**`pg_stat_statements` was never reset.** The top-5 slowest queries in all three
runs are seed statements, not workload statements. Run 3's headline
"53,969 ms" query is the `event_participants` seeder.

## What replaced them

`../README.md` describes the current design: frozen data volume, one variable
per phase, open-model load generation, statistics reset between seeding and
measurement, and repeated runs reported as median with range.
