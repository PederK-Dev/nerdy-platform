const http = require('http');
const os = require('os');

const PORT = process.env.PORT || 8080;
const VERSION = process.env.APP_VERSION || 'v1';
const ROLE = process.env.APP_ROLE || 'booking';        // 'booking' or 'pricing': one image, two services
const PRICING_URL = process.env.PRICING_URL || '';    // set on booking-api, so each booking calls pricing-api
const FAIL_RATE = Number(process.env.FAIL_RATE || 0); // fault switch, e.g. 0.05 = 5% errors
let ready = false;

// Simulate startup work before accepting traffic
setTimeout(() => { ready = true; }, 5000);

function send(res, status, body) {
  res.writeHead(status, { 'Content-Type': 'application/json' });
  res.end(JSON.stringify(body));
}

// One JSON line per event. Only startup and errors are logged, to keep log volume and cost down.
function log(level, event, fields = {}) {
  const line = JSON.stringify({ level, event, service: `${ROLE}-api`, version: VERSION, ...fields });
  if (level === 'error') console.error(line); else console.log(line);
}

// CPU-heavy work that stands in for price and route calculation
function calculatePrice() {
  let x = 0;
  for (let i = 0; i < 5e6; i++) x += Math.sqrt(i);
  return Math.round(x % 1000);
}

// booking-api -> pricing-api. OpenTelemetry adds the trace header to this call automatically.
function getPrice(callback) {
  let done = false;
  const finish = (err) => { if (!done) { done = true; callback(err); } };
  const req = http.get(`${PRICING_URL}/price`, { timeout: 2000 }, (res) => {
    res.resume();
    res.on('end', () => finish(res.statusCode === 200 ? null : new Error(`pricing-api returned ${res.statusCode}`)));
  });
  req.on('timeout', () => req.destroy(new Error('pricing-api timed out')));
  req.on('error', finish);
}

const server = http.createServer((req, res) => {
  const path = new URL(req.url, 'http://localhost').pathname;

  if (path === '/healthz') return send(res, 200, { status: 'alive' });
  if (path === '/ready') return ready ? send(res, 200, { status: 'ready' }) : send(res, 503, { status: 'starting' });
  if (path === '/version') return send(res, 200, { service: `${ROLE}-api`, version: VERSION, pod: os.hostname() });

  if (ROLE === 'pricing' && path === '/price') {
    const price = calculatePrice();
    if (Math.random() < FAIL_RATE) {
      log('error', 'price_failed', { reason: 'injected fault' });
      return send(res, 500, { error: 'pricing failed' });
    }
    return send(res, 200, { price });
  }

  if (ROLE === 'booking' && path === '/book') {
    // Same fault switch on booking-api: used by the pipeline to release a deliberately bad version
    if (Math.random() < FAIL_RATE) {
      log('error', 'booking_failed', { reason: 'injected fault' });
      return send(res, 500, { booked: false, error: 'booking failed' });
    }
    if (!PRICING_URL) {            // no pricing service set: work as in Milestone 2
      calculatePrice();
      return send(res, 201, { booked: true, version: VERSION });
    }
    return getPrice((err) => {
      if (err) {
        log('error', 'booking_failed', { reason: err.message });
        return send(res, 502, { booked: false, error: 'pricing unavailable' });
      }
      send(res, 201, { booked: true, version: VERSION });
    });
  }

  send(res, 404, { error: 'not found' });
});

server.listen(PORT, () => log('info', 'started', { port: PORT, pricingUrl: PRICING_URL || null, failRate: FAIL_RATE }));

// Graceful shutdown: stop taking new requests, finish the running ones, then exit
process.on('SIGTERM', () => {
  ready = false;
  server.close(() => process.exit(0));
});
