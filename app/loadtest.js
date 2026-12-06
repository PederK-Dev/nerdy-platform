import http from 'k6/http';
import { check, sleep } from 'k6';

// Steady load for measuring the SLOs, not for pushing the autoscaler
export const options = {
  stages: [
    { duration: '1m', target: 20 },  // ramp up to 20 virtual users
    { duration: '8m', target: 20 },  // hold steady
    { duration: '1m', target: 0 },   // ramp down
  ],
  thresholds: {
    http_req_failed: ['rate<0.0005'],  // availability SLO 99.95%
    http_req_duration: ['p(95)<200'],  // performance SLO under 200 ms
  },
};

const BASE_URL = __ENV.BASE_URL;

export default function () {
  const res = http.get(`${BASE_URL}/book`);
  check(res, { 'booking created (201)': (r) => r.status === 201 });
  sleep(0.5);
}
