from fastapi import FastAPI, HTTPException
from fastapi.responses import JSONResponse
import psycopg2
from psycopg2.extras import RealDictCursor
from contextlib import contextmanager
import os
from datetime import datetime, timedelta
import random
import string

app = FastAPI(title="Event Management Workload Service")

DB_CONFIG = {
    "host": os.getenv("POSTGRES_HOST", "haproxy"),
    "port": int(os.getenv("POSTGRES_PORT", "5433")),
    "database": os.getenv("POSTGRES_DB", "ugc_db"),
    "user": os.getenv("POSTGRES_USER", "postgres"),
    "password": os.getenv("POSTGRES_PASSWORD", "password")
}

@contextmanager
def get_db_connection():
    """Context manager for database connections"""
    conn = psycopg2.connect(**DB_CONFIG)
    try:
        yield conn
        conn.commit()
    except Exception as e:
        conn.rollback()
        raise e
    finally:
        conn.close()

def generate_ticket_code():
    """Generate random ticket code"""
    return ''.join(random.choices(string.ascii_uppercase + string.digits, k=12))

@app.get("/oltp/event-details/{event_id}")
async def get_event_details(event_id: int):
    """
    OLTP Read: Get event details with venue, hall, and author info (5+ table JOIN)
    Phase 2: Added participant count subquery
    """
    query = """
        SELECT
            e.id,
            e.title,
            e.description,
            e.start_time,
            e.end_time,
            e.status,
            e.max_attendees,
            e.average_rating,
            u.full_name as author_name,
            u.email as author_email,
            vh.name as hall_name,
            vh.capacity as hall_capacity,
            v.name as venue_name,
            v.address as venue_address,
            c.name as city_name,
            c.country_code,
            ec.name as category_name,
            (SELECT COUNT(*) FROM event_participants ep WHERE ep.event_id = e.id) as participant_count,
            (SELECT COUNT(*) FROM tickets t WHERE t.event_id = e.id) as ticket_count
        FROM events e
        JOIN users u ON e.author_id = u.id
        JOIN venue_halls vh ON e.hall_id = vh.id
        JOIN venues v ON vh.venue_id = v.id
        JOIN cities c ON v.city_id = c.id
        JOIN event_categories ec ON e.category_id = ec.id
        WHERE e.id = %s
    """

    try:
        with get_db_connection() as conn:
            with conn.cursor(cursor_factory=RealDictCursor) as cur:
                cur.execute(query, (event_id,))
                result = cur.fetchone()

                if not result:
                    raise HTTPException(status_code=404, detail="Event not found")

                return dict(result)
    except HTTPException:
        raise
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.post("/oltp/purchase-ticket")
async def purchase_ticket(event_id: int, user_id: int):
    """
    OLTP Write: Create a new ticket (INSERT)
    """
    query = """
        INSERT INTO tickets (event_id, user_id, ticket_code, status, created_at)
        VALUES (%s, %s, %s, 'issued', NOW())
        RETURNING id, ticket_code, created_at
    """

    ticket_code = generate_ticket_code()

    try:
        with get_db_connection() as conn:
            with conn.cursor(cursor_factory=RealDictCursor) as cur:
                cur.execute(query, (event_id, user_id, ticket_code))
                result = cur.fetchone()
                return dict(result)
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.put("/oltp/update-event-status")
async def update_event_status(event_id: int, new_status: str, changed_by: int):
    """
    OLTP Write: Update event status and log the change (UPDATE + INSERT)
    """
    select_query = "SELECT status FROM events WHERE id = %s"
    update_query = "UPDATE events SET status = %s WHERE id = %s"
    log_query = """
        INSERT INTO event_status_logs (event_id, changed_by, old_status, new_status, created_at)
        VALUES (%s, %s, %s, %s, NOW())
    """

    try:
        with get_db_connection() as conn:
            with conn.cursor(cursor_factory=RealDictCursor) as cur:
                cur.execute(select_query, (event_id,))
                old_status_row = cur.fetchone()

                if not old_status_row:
                    raise HTTPException(status_code=404, detail="Event not found")

                old_status = old_status_row['status']

                cur.execute(update_query, (new_status, event_id))

                cur.execute(log_query, (event_id, changed_by, old_status, new_status))

                return {
                    "event_id": event_id,
                    "old_status": old_status,
                    "new_status": new_status,
                    "changed_by": changed_by
                }
    except HTTPException:
        raise
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.get("/olap/revenue-by-category")
async def get_revenue_by_category(start_date: str = None, end_date: str = None):
    """
    OLAP: Aggregate revenue by event category with date range filtering
    Uses GROUP BY and aggregation functions
    """
    if not start_date:
        start_date = (datetime.now() - timedelta(days=90)).strftime("%Y-%m-%d")
    if not end_date:
        end_date = datetime.now().strftime("%Y-%m-%d")

    query = """
        SELECT
            ec.name as category_name,
            COUNT(DISTINCT e.id) as total_events,
            COUNT(t.id) as total_tickets_sold,
            SUM(bi.actual_amount) as total_spent,
            AVG(bi.actual_amount) as avg_budget_per_event,
            MAX(bi.actual_amount) as max_budget,
            MIN(bi.actual_amount) as min_budget
        FROM event_categories ec
        LEFT JOIN events e ON ec.id = e.category_id
        LEFT JOIN tickets t ON e.id = t.event_id
        LEFT JOIN budget_items bi ON e.id = bi.event_id
        WHERE e.created_at BETWEEN %s AND %s
        GROUP BY ec.id, ec.name
        ORDER BY total_tickets_sold DESC
    """

    try:
        with get_db_connection() as conn:
            with conn.cursor(cursor_factory=RealDictCursor) as cur:
                cur.execute(query, (start_date, end_date))
                results = cur.fetchall()
                return [dict(row) for row in results]
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.get("/olap/venue-utilization")
async def get_venue_utilization(days_back: int = 30):
    """
    OLAP: Venue utilization with window functions
    Shows booking rate and ranking for each venue
    """
    query = """
        WITH venue_stats AS (
            SELECT
                v.id,
                v.name as venue_name,
                c.name as city_name,
                COUNT(e.id) as events_count,
                SUM(vh.capacity) as total_capacity,
                COUNT(t.id) as total_tickets
            FROM venues v
            JOIN cities c ON v.city_id = c.id
            LEFT JOIN venue_halls vh ON v.id = vh.venue_id
            LEFT JOIN events e ON vh.id = e.hall_id
                AND e.start_time >= NOW() - INTERVAL '%s days'
            LEFT JOIN tickets t ON e.id = t.event_id
            GROUP BY v.id, v.name, c.name
        )
        SELECT
            venue_name,
            city_name,
            events_count,
            total_tickets,
            total_capacity,
            CASE
                WHEN total_capacity > 0
                THEN ROUND((total_tickets::numeric / total_capacity) * 100, 2)
                ELSE 0
            END as utilization_pct,
            RANK() OVER (ORDER BY events_count DESC) as venue_rank,
            ROW_NUMBER() OVER (PARTITION BY city_name ORDER BY events_count DESC) as city_rank
        FROM venue_stats
        ORDER BY events_count DESC
    """

    try:
        with get_db_connection() as conn:
            with conn.cursor(cursor_factory=RealDictCursor) as cur:
                cur.execute(query, (days_back,))
                results = cur.fetchall()
                return [dict(row) for row in results]
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.post("/logs/status-change")
async def log_status_change(event_id: int, changed_by: int, new_status: str):
    """
    Log/Time-series: Continuous logging of event status changes
    High-frequency inserts into event_status_logs table
    """
    query = """
        INSERT INTO event_status_logs
        (event_id, changed_by, old_status, new_status, created_at)
        SELECT %s, %s, status, %s, NOW()
        FROM events WHERE id = %s
        RETURNING id, created_at
    """

    try:
        with get_db_connection() as conn:
            with conn.cursor(cursor_factory=RealDictCursor) as cur:
                cur.execute(query, (event_id, changed_by, new_status, event_id))
                result = cur.fetchone()

                if not result:
                    raise HTTPException(status_code=404, detail="Event not found")

                return dict(result)
    except HTTPException:
        raise
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.get("/health")
async def health_check():
    """Health check endpoint"""
    try:
        with get_db_connection() as conn:
            with conn.cursor() as cur:
                cur.execute("SELECT 1")
                return {"status": "healthy", "database": "connected"}
    except Exception as e:
        return JSONResponse(
            status_code=503,
            content={"status": "unhealthy", "error": str(e)}
        )

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8000)