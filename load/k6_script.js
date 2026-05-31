import http from 'k6/http';
import { check, sleep } from 'k6';
import { Rate, Trend } from 'k6/metrics';

const errorRate = new Rate('errors');
const oltpReadDuration = new Trend('oltp_read_duration');
const oltpWriteDuration = new Trend('oltp_write_duration');
const olapDuration = new Trend('olap_duration');
const logDuration = new Trend('log_duration');

export const options = {
    stages: [
        { duration: '1m', target: 10 },
        { duration: '3m', target: 10 },
        { duration: '30s', target: 0 },
    ],
    thresholds: {
        'http_req_duration': ['p(95)<2000'],
        'errors': ['rate<0.1'],
    },
    summaryExport: 'k6_summary.json',
};

const BASE_URL = __ENV.WORKLOAD_URL || 'http://localhost:8000';

function randomInt(min, max) {
    return Math.floor(Math.random() * (max - min + 1)) + min;
}

export default function () {
    const scenario = Math.random();

    if (scenario < 0.5) {
        oltpRead();
    }
    else if (scenario < 0.75) {
        oltpWrite();
    }
    else if (scenario < 0.9) {
        olapQueries();
    }
    else {
        logWrites();
    }
    sleep(randomInt(1, 3));
}

function oltpRead() {
    const eventId = randomInt(1, 10000);

    const res = http.get(`${BASE_URL}/oltp/event-details/${eventId}`);

    const success = check(res, {
        'OLTP Read: status is 200 or 404': (r) => r.status === 200 || r.status === 404,
        'OLTP Read: response time < 500ms': (r) => r.timings.duration < 500,
    });

    oltpReadDuration.add(res.timings.duration);
    errorRate.add(!success);
}

function oltpWrite() {
    const action = Math.random();
    
    if (action < 0.6) {
        purchaseTicket();
    } else {
        updateEventStatus();
    }
}

function purchaseTicket() {
    const eventId = randomInt(1, 10000);
    const userId = randomInt(1, 5000);
    
    const res = http.post(
        `${BASE_URL}/oltp/purchase-ticket?event_id=${eventId}&user_id=${userId}`,
        null,
        {
            headers: { 'Content-Type': 'application/json' },
        }
    );
    
    const success = check(res, {
        'Purchase Ticket: status is 200': (r) => r.status === 200,
        'Purchase Ticket: has ticket_code': (r) => {
            try {
                const body = JSON.parse(r.body);
                return body.ticket_code !== undefined;
            } catch (e) {
                return false;
            }
        },
    });
    
    oltpWriteDuration.add(res.timings.duration);
    errorRate.add(!success);
}

function updateEventStatus() {
    const eventId = randomInt(1, 10000);
    const userId = randomInt(1, 500);
    const statuses = ['draft', 'published', 'cancelled', 'completed'];
    const newStatus = statuses[randomInt(0, statuses.length - 1)];
    
    const res = http.put(
        `${BASE_URL}/oltp/update-event-status?event_id=${eventId}&new_status=${newStatus}&changed_by=${userId}`,
        null,
        {
            headers: { 'Content-Type': 'application/json' },
        }
    );
    
    const success = check(res, {
        'Update Status: status is 200 or 404': (r) => r.status === 200 || r.status === 404,
    });
    
    oltpWriteDuration.add(res.timings.duration);
    errorRate.add(!success);
}

function olapQueries() {
    const query = Math.random();
    
    if (query < 0.5) {
        revenueByCategory();
    } else {
        venueUtilization();
    }
}

function revenueByCategory() {
    const daysBack = randomInt(30, 180);
    const endDate = new Date().toISOString().split('T')[0];
    const startDate = new Date(Date.now() - daysBack * 24 * 60 * 60 * 1000)
        .toISOString().split('T')[0];
    
    const res = http.get(
        `${BASE_URL}/olap/revenue-by-category?start_date=${startDate}&end_date=${endDate}`
    );
    
    const success = check(res, {
        'OLAP Revenue: status is 200': (r) => r.status === 200,
        'OLAP Revenue: has results': (r) => {
            try {
                const body = JSON.parse(r.body);
                return Array.isArray(body);
            } catch (e) {
                return false;
            }
        },
    });
    
    olapDuration.add(res.timings.duration);
    errorRate.add(!success);
}

function venueUtilization() {
    const daysBack = randomInt(7, 90);
    
    const res = http.get(
        `${BASE_URL}/olap/venue-utilization?days_back=${daysBack}`
    );
    
    const success = check(res, {
        'OLAP Venue: status is 200': (r) => r.status === 200,
        'OLAP Venue: response time < 3s': (r) => r.timings.duration < 3000,
    });
    
    olapDuration.add(res.timings.duration);
    errorRate.add(!success);
}

function logWrites() {
    const eventId = randomInt(1, 10000);
    const userId = randomInt(1, 500);
    const statuses = ['draft', 'published', 'cancelled', 'completed', 'pending_approval'];
    const newStatus = statuses[randomInt(0, statuses.length - 1)];
    
    const res = http.post(
        `${BASE_URL}/logs/status-change?event_id=${eventId}&changed_by=${userId}&new_status=${newStatus}`,
        null,
        {
            headers: { 'Content-Type': 'application/json' },
        }
    );
    
    const success = check(res, {
        'Log Write: status is 200 or 404': (r) => r.status === 200 || r.status === 404,
        'Log Write: response time < 200ms': (r) => r.timings.duration < 200,
    });
    
    logDuration.add(res.timings.duration);
    errorRate.add(!success);
}

export function handleSummary(data) {
    return {
        '/profiling/k6_summary.json': JSON.stringify(data, null, 2),
        'stdout': textSummary(data, { indent: ' ', enableColors: true }),
    };
}

function textSummary(data, options) {
    const indent = options.indent || '';
    const colors = options.enableColors;
    
    let summary = '\n' + indent + '=== Load Test Summary ===\n\n';
    
    if (data.metrics) {
        summary += indent + 'Metrics:\n';
        for (const [name, metric] of Object.entries(data.metrics)) {
            if (metric.values) {
                summary += indent + `  ${name}:\n`;
                summary += indent + `    avg: ${metric.values.avg?.toFixed(2)}\n`;
                summary += indent + `    p95: ${metric.values['p(95)']?.toFixed(2)}\n`;
                summary += indent + `    max: ${metric.values.max?.toFixed(2)}\n`;
            }
        }
    }
    
    return summary;
}