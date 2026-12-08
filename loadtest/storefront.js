// Load test for the scaling demo: simulated shoppers browsing the storefront.
// Run with Docker (no install needed):
//   docker run --rm -i -e BASE_URL=http://<lb-ip> grafana/k6 run - < loadtest/storefront.js
// Ramp up, hold, ramp down: long enough for the autoscaler to add VMs (it
// reacts after ~1-3 min of high CPU) and remove them again.
import http from "k6/http";
import { check, sleep } from "k6";

const BASE = __ENV.BASE_URL;
const PEAK = Number(__ENV.PEAK_VUS || 150);

export const options = {
  stages: [
    { duration: "2m", target: Math.round(PEAK / 3) },
    { duration: "3m", target: PEAK },
    { duration: "8m", target: PEAK },
    { duration: "2m", target: 0 },
  ],
  thresholds: {
    http_req_failed: ["rate<0.01"],
    http_req_duration: ["p(95)<1500"],
  },
};

export default function () {
  const home = http.get(`${BASE}/`);
  check(home, { "home 200": (r) => r.status === 200 });

  const products = http.get(`${BASE}/api/products`);
  check(products, { "products 200": (r) => r.status === 200 });

  http.get(`${BASE}/api/categories`);

  let ids = [];
  try {
    const body = products.json();
    const list = Array.isArray(body) ? body : body.content || body.items || [];
    ids = list.map((p) => p.id).filter(Boolean);
  } catch (e) {
    // non-JSON response: counted as failed by the check above
  }
  if (ids.length) {
    const id = ids[Math.floor(Math.random() * ids.length)];
    check(http.get(`${BASE}/api/products/${id}`), { "detail 200": (r) => r.status === 200 });
  }
  sleep(1);
}
