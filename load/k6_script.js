import http from 'k6/http';
import { check } from 'k6';
import { Trend, Rate, Counter } from 'k6/metrics';

const BASE_URL = __ENV.WORKLOAD_URL || 'http://localhost:8000';
const PROFILE_TAG = __ENV.PROFILE_TAG || 'run';
const OLAP_SOURCE = __ENV.OLAP_SOURCE || 'live';

const WARMUP_RATE = parseInt(__ENV.WARMUP_RATE || '20', 10);
const WARMUP_DURATION = __ENV.WARMUP_DURATION || '1m';
const START_RATE = parseInt(__ENV.START_RATE || '25', 10);
const MAX_RATE = parseInt(__ENV.MAX_RATE || '400', 10);
const STEP_DURATION = __ENV.STEP_DURATION || '1m';
const MAX_VUS = parseInt(__ENV.MAX_VUS || '400', 10);

const oltpReadDuration = new Trend('oltp_read_duration', true);
const oltpWriteDuration = new Trend('oltp_write_duration', true);
const olapDuration = new Trend('olap_duration', true);
const logDuration = new Trend('log_duration', true);

const errorRate = new Rate('errors');
const notFoundCount = new Counter('not_found_responses');

function mulberry32(seed) {
  let a = seed >>> 0;
  return function () {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function rampStages() {
  const stages = [];
  const steps = 4;
  for (let i = 1; i <= steps; i++) {
    const target = Math.round(START_RATE + ((MAX_RATE - START_RATE) * i) / steps);
    stages.push({ duration: STEP_DURATION, target: target });
  }
  return stages;
}

export const options = {
  scenarios: {
    warmup: {
      executor: 'constant-arrival-rate',
      rate: WARMUP_RATE,
      timeUnit: '1s',
      duration: WARMUP_DURATION,
      preAllocatedVUs: 50,
      maxVUs: MAX_VUS,
      tags: { phase: 'warmup' },
      gracefulStop: '10s',
    },
    measure: {
      executor: 'ramping-arrival-rate',
      startTime: WARMUP_DURATION,
      startRate: START_RATE,
      timeUnit: '1s',
      preAllocatedVUs: 50,
      maxVUs: MAX_VUS,
      stages: rampStages(),
      tags: { phase: 'measure' },
      gracefulStop: '30s',
    },
  },
  thresholds: {
    'http_req_failed{phase:measure}': ['rate<0.01'],
    'http_req_duration{endpoint:oltp_read,phase:measure}': ['p(95)<200'],
    'http_req_duration{endpoint:oltp_purchase,phase:measure}': ['p(95)<200'],
    'http_req_duration{endpoint:oltp_status,phase:measure}': ['p(95)<200'],
    'http_req_duration{endpoint:log_write,phase:measure}': ['p(95)<100'],
    'http_req_duration{endpoint:olap_revenue,phase:measure}': ['p(95)<2000'],
    'http_req_duration{endpoint:olap_venue,phase:measure}': ['p(95)<2000'],
    'errors{phase:measure}': ['rate<0.01'],
  },
};

export function setup() {
  const rangesRes = http.get(`${BASE_URL}/meta/id-ranges`);
  if (rangesRes.status !== 200) {
    throw new Error(
      `cannot read /meta/id-ranges (status ${rangesRes.status}). ` +
        'The database is probably not seeded - aborting rather than running ' +
        'against a key space that does not exist.'
    );
  }
  const ranges = JSON.parse(rangesRes.body);

  let dbStats = null;
  const statsRes = http.get(`${BASE_URL}/meta/db-stats`);
  if (statsRes.status === 200) {
    dbStats = JSON.parse(statsRes.body);
  }

  return { ranges: ranges, dbStats: dbStats, olapSource: OLAP_SOURCE };
}

export default function (data) {
  const rnd = mulberry32(__VU * 1000003 + __ITER);
  const r = rnd();

  if (r < 0.5) {
    oltpRead(data, rnd);
  } else if (r < 0.65) {
    purchaseTicket(data, rnd);
  } else if (r < 0.75) {
    updateEventStatus(data, rnd);
  } else if (r < 0.9) {
    olapQuery(data, rnd);
  } else {
    logWrite(data, rnd);
  }
}

function pickId(rnd, min, max) {
  return min + Math.floor(rnd() * (max - min + 1));
}

function record(res, trend, name, allow404) {
  const ok = res.status === 200 || (allow404 && res.status === 404);
  if (res.status === 404) {
    notFoundCount.add(1);
  }
  trend.add(res.timings.duration);
  errorRate.add(!ok);
  check(res, { [`${name}: expected status`]: () => ok });
  return ok;
}

function oltpRead(data, rnd) {
  const id = pickId(rnd, data.ranges.event_id_min, data.ranges.event_id_max);
  const res = http.get(`${BASE_URL}/oltp/event-details/${id}`, {
    tags: { endpoint: 'oltp_read' },
  });
  record(res, oltpReadDuration, 'oltp_read', true);
}

function purchaseTicket(data, rnd) {
  const eventId = pickId(rnd, data.ranges.event_id_min, data.ranges.event_id_max);
  const userId = pickId(rnd, data.ranges.user_id_min, data.ranges.user_id_max);
  const res = http.post(
    `${BASE_URL}/oltp/purchase-ticket?event_id=${eventId}&user_id=${userId}`,
    null,
    { tags: { endpoint: 'oltp_purchase' } }
  );
  record(res, oltpWriteDuration, 'oltp_purchase', false);
}

function updateEventStatus(data, rnd) {
  const eventId = pickId(rnd, data.ranges.event_id_min, data.ranges.event_id_max);
  const userId = pickId(rnd, data.ranges.user_id_min, data.ranges.user_id_max);
  const statuses = ['draft', 'published', 'cancelled', 'completed'];
  const status = statuses[Math.floor(rnd() * statuses.length)];

  const res = http.put(
    `${BASE_URL}/oltp/update-event-status?event_id=${eventId}&new_status=${status}&changed_by=${userId}`,
    null,
    { tags: { endpoint: 'oltp_status' } }
  );
  record(res, oltpWriteDuration, 'oltp_status', false);
}

function olapQuery(data, rnd) {
  const src = data.olapSource;
  if (rnd() < 0.5) {
    const daysBack = 30 + Math.floor(rnd() * 151);
    const res = http.get(
      `${BASE_URL}/olap/revenue-by-category?days_back=${daysBack}&source=${src}`,
      { tags: { endpoint: 'olap_revenue', olap_source: src } }
    );
    record(res, olapDuration, 'olap_revenue', false);
  } else {
    const daysBack = 7 + Math.floor(rnd() * 84);
    const res = http.get(
      `${BASE_URL}/olap/venue-utilization?days_back=${daysBack}&source=${src}`,
      { tags: { endpoint: 'olap_venue', olap_source: src } }
    );
    record(res, olapDuration, 'olap_venue', false);
  }
}

function logWrite(data, rnd) {
  const eventId = pickId(rnd, data.ranges.event_id_min, data.ranges.event_id_max);
  const userId = pickId(rnd, data.ranges.user_id_min, data.ranges.user_id_max);
  const statuses = ['draft', 'published', 'cancelled', 'completed', 'pending_approval'];
  const status = statuses[Math.floor(rnd() * statuses.length)];

  const res = http.post(
    `${BASE_URL}/logs/status-change?event_id=${eventId}&changed_by=${userId}&new_status=${status}`,
    null,
    { tags: { endpoint: 'log_write' } }
  );
  record(res, logDuration, 'log_write', true);
}

export function handleSummary(data) {
  const outDir = `/profiling/${PROFILE_TAG}`;
  const enriched = Object.assign({}, data, {
    run_config: {
      profile_tag: PROFILE_TAG,
      olap_source: OLAP_SOURCE,
      warmup_rate: WARMUP_RATE,
      warmup_duration: WARMUP_DURATION,
      start_rate: START_RATE,
      max_rate: MAX_RATE,
      step_duration: STEP_DURATION,
      max_vus: MAX_VUS,
      generated_at: new Date().toISOString(),
    },
  });

  const out = {};
  out[`${outDir}/k6_summary.json`] = JSON.stringify(enriched, null, 2);
  out['stdout'] = textSummary(data);
  return out;
}

function textSummary(data) {
  const lines = [];
  const m = data.metrics || {};

  function fmt(v) {
    return v === undefined || v === null ? '-' : Number(v).toFixed(2);
  }

  lines.push('');
  lines.push('=== Load test summary ===');
  lines.push('');

  const reqs = m.http_reqs && m.http_reqs.values;
  const failed = m.http_req_failed && m.http_req_failed.values;
  if (reqs) {
    lines.push(`  requests:       ${reqs.count}  (${fmt(reqs.rate)}/s overall)`);
  }
  if (failed) {
    lines.push(`  failed:         ${fmt(failed.rate * 100)}%`);
  }
  if (m.not_found_responses) {
    lines.push(`  404 responses:  ${m.not_found_responses.values.count}`);
  }
  lines.push('');
  lines.push('  latency by metric (ms):');
  lines.push('    metric                     avg      p50      p95      p99      max');

  for (const name of Object.keys(m)) {
    const metric = m[name];
    if (!metric.values || metric.values['p(95)'] === undefined) continue;
    const v = metric.values;
    lines.push(
      '    ' +
        name.padEnd(24) +
        fmt(v.avg).padStart(8) +
        fmt(v.med).padStart(9) +
        fmt(v['p(95)']).padStart(9) +
        fmt(v['p(99)']).padStart(9) +
        fmt(v.max).padStart(9)
    );
  }

  lines.push('');
  lines.push('  Per-endpoint percentiles are in the JSON summary; the threshold');
  lines.push('  block reports them per endpoint tag.');
  lines.push('');
  return lines.join('\n');
}
