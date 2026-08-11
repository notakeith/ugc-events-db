import os
import random
import string
from contextlib import contextmanager
from typing import Optional

from psycopg2 import errors, pool
from psycopg2.extras import RealDictCursor
from fastapi import FastAPI, HTTPException, Query
from fastapi.responses import JSONResponse

app = FastAPI(title="Event Management Workload Service")

DB_CONFIG = {
    "host": os.getenv("POSTGRES_HOST", "haproxy"),
    "port": int(os.getenv("POSTGRES_PORT", "5433")),
    "database": os.getenv("POSTGRES_DB", "ugc_platform"),
    "user": os.getenv("POSTGRES_USER", "postgres"),
    "password": os.getenv("POSTGRES_PASSWORD", "password"),
    "application_name": "workload",
}

POOL_MIN = int(os.getenv("POOL_MIN", "5"))
POOL_MAX = int(os.getenv("POOL_MAX", "50"))

_pool: Optional[pool.ThreadedConnectionPool] = None

_schema: dict = {}
_event_details_sql: str = ""


def _detect_schema(conn) -> dict:
    """Introspect which post-006 schema objects are present."""
    with conn.cursor() as cur:
        cur.execute("""
            SELECT
                to_regclass('public.event_participants') IS NOT NULL,
                EXISTS (SELECT 1 FROM information_schema.columns
                        WHERE table_name='events' AND column_name='max_attendees'),
                EXISTS (SELECT 1 FROM information_schema.columns
                        WHERE table_name='events' AND column_name='average_rating'),
                to_regclass('public.mv_category_revenue_stats') IS NOT NULL,
                EXISTS (SELECT 1 FROM pg_partitioned_table pt
                        JOIN pg_class c ON c.oid = pt.partrelid
                        WHERE c.relname = 'event_status_logs')
        """)
        row = cur.fetchone()
    return {
        "has_event_participants": row[0],
        "has_max_attendees": row[1],
        "has_average_rating": row[2],
        "has_materialized_views": row[3],
        "logs_partitioned": row[4],
    }


def _build_event_details_sql(schema: dict) -> str:
    extra_cols = []
    if schema["has_max_attendees"]:
        extra_cols.append("e.max_attendees")
    if schema["has_average_rating"]:
        extra_cols.append("e.average_rating")
    if schema["has_event_participants"]:
        extra_cols.append(
            "(SELECT COUNT(*) FROM event_participants ep WHERE ep.event_id = e.id) AS participant_count"
        )
    extra = ("," + ",\n            ".join(extra_cols)) if extra_cols else ""

    return f"""
        SELECT
            e.id, e.title, e.description, e.start_time, e.end_time, e.status,
            u.full_name AS author_name, u.email AS author_email,
            vh.name AS hall_name, vh.capacity AS hall_capacity,
            v.name AS venue_name, v.address AS venue_address,
            c.name AS city_name, c.country_code,
            ec.name AS category_name,
            (SELECT COUNT(*) FROM tickets t WHERE t.event_id = e.id) AS ticket_count{extra}
        FROM events e
        JOIN users u             ON e.author_id   = u.id
        JOIN venue_halls vh      ON e.hall_id     = vh.id
        JOIN venues v            ON vh.venue_id   = v.id
        JOIN cities c            ON v.city_id     = c.id
        JOIN event_categories ec ON e.category_id = ec.id
        WHERE e.id = %s
    """


@app.on_event("startup")
def _init_pool() -> None:
    global _pool, _schema, _event_details_sql
    _pool = pool.ThreadedConnectionPool(POOL_MIN, POOL_MAX, **DB_CONFIG)
    conn = _pool.getconn()
    try:
        _schema = _detect_schema(conn)
    finally:
        _pool.putconn(conn)
    _event_details_sql = _build_event_details_sql(_schema)


@app.on_event("shutdown")
def _close_pool() -> None:
    if _pool is not None:
        _pool.closeall()


@contextmanager
def get_db_connection():
    if _pool is None:
        raise RuntimeError("connection pool is not initialised")
    conn = _pool.getconn()
    try:
        yield conn
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        _pool.putconn(conn)


def generate_ticket_code() -> str:
    return "".join(random.choices(string.ascii_uppercase + string.digits, k=12))


@app.get("/meta/id-ranges")
def id_ranges():
    """Actual primary key ranges and row counts."""
    query = """
        SELECT
            (SELECT MIN(id) FROM events) AS event_id_min,
            (SELECT MAX(id) FROM events) AS event_id_max,
            (SELECT COUNT(*) FROM events) AS event_count,
            (SELECT MIN(id) FROM users)  AS user_id_min,
            (SELECT MAX(id) FROM users)  AS user_id_max,
            (SELECT COUNT(*) FROM users) AS user_count
    """
    with get_db_connection() as conn:
        with conn.cursor(cursor_factory=RealDictCursor) as cur:
            cur.execute(query)
            row = cur.fetchone()

    if not row or not row["event_count"] or not row["user_count"]:
        raise HTTPException(status_code=503, detail="database is not seeded")
    return dict(row)


@app.get("/meta/db-stats")
def db_stats():
    """Cache state and dataset size."""
    query = """
        SELECT
            pg_database_size(current_database())                 AS db_size_bytes,
            pg_size_pretty(pg_database_size(current_database())) AS db_size,
            current_setting('shared_buffers')                    AS shared_buffers,
            (SELECT setting::BIGINT * 8192 FROM pg_settings WHERE name = 'shared_buffers')
                                                                 AS shared_buffers_bytes,
            current_setting('work_mem')                          AS work_mem,
            current_setting('effective_cache_size')              AS effective_cache_size,
            (SELECT SUM(heap_blks_hit)  FROM pg_statio_user_tables) AS heap_blks_hit,
            (SELECT SUM(heap_blks_read) FROM pg_statio_user_tables) AS heap_blks_read
    """
    with get_db_connection() as conn:
        with conn.cursor(cursor_factory=RealDictCursor) as cur:
            cur.execute(query)
            row = dict(cur.fetchone())

    hit = row.get("heap_blks_hit") or 0
    read = row.get("heap_blks_read") or 0
    row["cache_hit_ratio"] = round(hit / (hit + read), 6) if (hit + read) else None
    row["fits_in_shared_buffers"] = bool(
        row["shared_buffers_bytes"] and row["db_size_bytes"] < row["shared_buffers_bytes"]
    )
    return row


@app.get("/meta/schema")
def schema_features():
    """Which optional schema objects the service found at startup."""
    return _schema


@app.get("/oltp/event-details/{event_id}")
def get_event_details(event_id: int):
    """Read path: event with author, hall, venue, city, category, plus counts."""
    with get_db_connection() as conn:
        with conn.cursor(cursor_factory=RealDictCursor) as cur:
            cur.execute(_event_details_sql, (event_id,))
            result = cur.fetchone()

    if not result:
        raise HTTPException(status_code=404, detail="Event not found")
    return dict(result)


@app.post("/oltp/purchase-ticket")
def purchase_ticket(event_id: int, user_id: int):
    """Write path: insert a ticket."""
    query = """
        INSERT INTO tickets (event_id, user_id, ticket_code, status, created_at)
        VALUES (%s, %s, %s, 'issued', NOW())
        RETURNING id, ticket_code, created_at
    """
    try:
        with get_db_connection() as conn:
            with conn.cursor(cursor_factory=RealDictCursor) as cur:
                cur.execute(query, (event_id, user_id, generate_ticket_code()))
                return dict(cur.fetchone())
    except errors.ForeignKeyViolation:
        raise HTTPException(status_code=404, detail="Event or user not found")
    except errors.UniqueViolation:
        raise HTTPException(status_code=409, detail="Ticket code collision")


@app.put("/oltp/update-event-status")
def update_event_status(event_id: int, new_status: str, changed_by: int):
    """Write path: update status and append to the audit log in one transaction."""
    log_query = """
        INSERT INTO event_status_logs (event_id, changed_by, old_status, new_status, created_at)
        VALUES (%s, %s, %s, %s, NOW())
    """
    with get_db_connection() as conn:
        with conn.cursor(cursor_factory=RealDictCursor) as cur:
            cur.execute("SELECT status FROM events WHERE id = %s FOR UPDATE", (event_id,))
            row = cur.fetchone()
            if not row:
                raise HTTPException(status_code=404, detail="Event not found")
            old_status = row["status"]

            cur.execute("UPDATE events SET status = %s WHERE id = %s", (new_status, event_id))
            cur.execute(log_query, (event_id, changed_by, old_status, new_status))

    return {
        "event_id": event_id,
        "old_status": old_status,
        "new_status": new_status,
        "changed_by": changed_by,
    }


@app.get("/olap/revenue-by-category")
def get_revenue_by_category(
    days_back: int = Query(90, ge=1, le=3650),
    source: str = Query("live", pattern="^(live|mv)$"),
):
    """Aggregate spend and ticket counts per category over a rolling window."""
    if source == "mv" and not _schema.get("has_materialized_views"):
        raise HTTPException(
            status_code=409,
            detail="materialized views are not present at this migration level",
        )

    if source == "mv":
        query = """
            SELECT category_name, total_events, total_tickets_sold,
                   total_actual_spent AS total_spent,
                   avg_budget_per_event, max_budget, min_budget, refreshed_at
            FROM mv_category_revenue_stats
            ORDER BY total_tickets_sold DESC
        """
        params: tuple = ()
    else:
        query = """
            SELECT
                ec.name AS category_name,
                COUNT(DISTINCT e.id)  AS total_events,
                COUNT(t.id)           AS total_tickets_sold,
                SUM(bi.actual_amount) AS total_spent,
                AVG(bi.actual_amount) AS avg_budget_per_event,
                MAX(bi.actual_amount) AS max_budget,
                MIN(bi.actual_amount) AS min_budget
            FROM event_categories ec
            LEFT JOIN events e
                   ON ec.id = e.category_id
                  AND e.created_at >= NOW() - make_interval(days => %s)
            LEFT JOIN tickets t       ON e.id = t.event_id
            LEFT JOIN budget_items bi ON e.id = bi.event_id
            GROUP BY ec.id, ec.name
            ORDER BY total_tickets_sold DESC
        """
        params = (days_back,)

    with get_db_connection() as conn:
        with conn.cursor(cursor_factory=RealDictCursor) as cur:
            cur.execute(query, params)
            return [dict(row) for row in cur.fetchall()]


@app.get("/olap/venue-utilization")
def get_venue_utilization(
    days_back: int = Query(30, ge=1, le=3650),
    source: str = Query("live", pattern="^(live|mv)$"),
):
    """Venue utilization with ranking window functions."""
    if source == "mv" and not _schema.get("has_materialized_views"):
        raise HTTPException(
            status_code=409,
            detail="materialized views are not present at this migration level",
        )

    if source == "mv":
        query = """
            SELECT venue_name, city_name,
                   total_events       AS events_count,
                   total_tickets_sold AS total_tickets,
                   total_capacity,
                   overall_utilization_pct AS utilization_pct,
                   RANK()       OVER (ORDER BY total_events DESC) AS venue_rank,
                   ROW_NUMBER() OVER (PARTITION BY city_name ORDER BY total_events DESC) AS city_rank,
                   refreshed_at
            FROM mv_venue_utilization_stats
            ORDER BY total_events DESC
        """
        params: tuple = ()
    else:
        query = """
            WITH venue_stats AS (
                SELECT
                    v.id, v.name AS venue_name, c.name AS city_name,
                    COUNT(e.id)      AS events_count,
                    SUM(vh.capacity) AS total_capacity,
                    COUNT(t.id)      AS total_tickets
                FROM venues v
                JOIN cities c ON v.city_id = c.id
                LEFT JOIN venue_halls vh ON v.id = vh.venue_id
                LEFT JOIN events e
                       ON vh.id = e.hall_id
                      AND e.start_time >= NOW() - make_interval(days => %s)
                LEFT JOIN tickets t ON e.id = t.event_id
                GROUP BY v.id, v.name, c.name
            )
            SELECT
                venue_name, city_name, events_count, total_tickets, total_capacity,
                CASE WHEN total_capacity > 0
                     THEN ROUND((total_tickets::numeric / total_capacity) * 100, 2)
                     ELSE 0 END AS utilization_pct,
                RANK()       OVER (ORDER BY events_count DESC) AS venue_rank,
                ROW_NUMBER() OVER (PARTITION BY city_name ORDER BY events_count DESC) AS city_rank
            FROM venue_stats
            ORDER BY events_count DESC
        """
        params = (days_back,)

    with get_db_connection() as conn:
        with conn.cursor(cursor_factory=RealDictCursor) as cur:
            cur.execute(query, params)
            return [dict(row) for row in cur.fetchall()]


@app.post("/admin/refresh-analytics")
def refresh_analytics(concurrently: bool = True):
    """Refresh both materialized views and return the measured cost per view."""
    with get_db_connection() as conn:
        with conn.cursor(cursor_factory=RealDictCursor) as cur:
            cur.execute("SELECT * FROM refresh_analytics_views(%s)", (concurrently,))
            return [dict(row) for row in cur.fetchall()]


@app.post("/logs/status-change")
def log_status_change(event_id: int, changed_by: int, new_status: str):
    """High-frequency append to the partitioned audit table."""
    query = """
        INSERT INTO event_status_logs (event_id, changed_by, old_status, new_status, created_at)
        SELECT %s, %s, status, %s, NOW()
        FROM events WHERE id = %s
        RETURNING id, created_at
    """
    with get_db_connection() as conn:
        with conn.cursor(cursor_factory=RealDictCursor) as cur:
            cur.execute(query, (event_id, changed_by, new_status, event_id))
            result = cur.fetchone()

    if not result:
        raise HTTPException(status_code=404, detail="Event not found")
    return dict(result)


@app.get("/health")
def health_check():
    try:
        with get_db_connection() as conn:
            with conn.cursor() as cur:
                cur.execute("SELECT 1")
        return {"status": "healthy", "database": "connected"}
    except Exception as e:
        return JSONResponse(
            status_code=503,
            content={"status": "unhealthy", "error": str(e)},
        )


if __name__ == "__main__":
    import uvicorn

    uvicorn.run(app, host="0.0.0.0", port=8000)
