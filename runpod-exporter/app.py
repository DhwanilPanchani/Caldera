"""Read-only RunPod cost exporter (Phase 6a).

Polls GET /v2/pods and exposes what is running and what it costs per hour, so Grafana can
show "is anything billing right now". It only ever issues GET requests; it never creates,
stops or deletes anything. The API key comes from RUNPOD_API_KEY_READONLY (a read-only key) and is never logged.

Metrics
  runpod_pod_count                          number of pods on the account
  runpod_pods{status}                       pods per status
  runpod_cost_per_hour_usd                  sum of the hourly rate of all pods ($0 when none)
  runpod_pod_cost_per_hour_usd{...}         per pod
  runpod_pod_age_seconds{...}               seconds since the pod was created
  runpod_exporter_up                        1 if the last poll succeeded
  runpod_exporter_last_success_timestamp_seconds
  runpod_exporter_poll_errors_total
On a failed poll the last good pod data is kept and runpod_exporter_up drops to 0.
"""
import datetime
import json
import logging
import os
import threading
import time
import urllib.error
import urllib.request

from prometheus_client import start_http_server
from prometheus_client.core import REGISTRY, CounterMetricFamily, GaugeMetricFamily

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("runpod-exporter")

API_BASE = os.environ.get("RUNPOD_API_BASE", "https://api.runpod.io").rstrip("/")
if not (API_BASE.startswith("https://") or API_BASE.startswith(("http://127.0.0.1", "http://localhost"))):
    raise SystemExit("RUNPOD_API_BASE must be https:// (or localhost for tests)")
API_KEY = os.environ["RUNPOD_API_KEY_READONLY"]
INTERVAL = int(os.environ.get("POLL_INTERVAL_SECONDS", "30"))
PORT = int(os.environ.get("PORT", "8080"))

_lock = threading.Lock()
_state = {"pods": [], "up": 0, "last_success": 0.0, "errors": 0}


def fetch_pods():
    req = urllib.request.Request(
        API_BASE + "/v2/pods", method="GET",
        headers={"Authorization": "Bearer " + API_KEY, "Accept": "application/json", "User-Agent": "caldera-runpod-exporter/0.1"})
    with urllib.request.urlopen(req, timeout=10) as r:
        data = json.loads(r.read())
    return data.get("pods", data) if isinstance(data, dict) else data


def poll_forever():
    while True:
        try:
            pods = fetch_pods()
            with _lock:
                _state.update(pods=pods, up=1, last_success=time.time())
            log.info("poll ok: %d pod(s)", len(pods))
        except urllib.error.HTTPError as e:
            _fail("HTTP %s" % e.code)
        except Exception as e:  # noqa: BLE001 - keep polling whatever happens
            _fail(type(e).__name__)
        time.sleep(INTERVAL)


def _fail(reason):
    with _lock:
        _state["up"] = 0
        _state["errors"] += 1
    log.warning("poll failed: %s", reason)


def _age(p):
    ts = p.get("createdAt")
    try:
        c = datetime.datetime.fromisoformat(ts.replace("Z", "+00:00"))
        return max(0.0, (datetime.datetime.now(datetime.timezone.utc) - c).total_seconds())
    except Exception:  # noqa: BLE001
        return 0.0


class RunpodCollector:
    def collect(self):
        with _lock:
            pods, up, last, errs = list(_state["pods"]), _state["up"], _state["last_success"], _state["errors"]
        yield GaugeMetricFamily("runpod_exporter_up", "1 if the last RunPod API poll succeeded", value=up)
        yield GaugeMetricFamily("runpod_exporter_last_success_timestamp_seconds", "Unix time of the last successful poll", value=last)
        yield CounterMetricFamily("runpod_exporter_poll_errors", "Failed RunPod API polls", value=errs)
        yield GaugeMetricFamily("runpod_pod_count", "Pods on the RunPod account", value=len(pods))
        by_status = {}
        for p in pods:
            by_status[p.get("status", "UNKNOWN")] = by_status.get(p.get("status", "UNKNOWN"), 0) + 1
        g = GaugeMetricFamily("runpod_pods", "Pods per status", labels=["status"])
        for st, n in sorted(by_status.items()):
            g.add_metric([st], n)
        yield g
        yield GaugeMetricFamily("runpod_cost_per_hour_usd", "Sum of the current hourly rate of all pods in USD",
                                value=round(sum(float(p.get("cost") or 0) for p in pods), 6))
        cost = GaugeMetricFamily("runpod_pod_cost_per_hour_usd", "Hourly rate of one pod in USD",
                                 labels=["pod_id", "name", "cloud", "hardware", "status"])
        age = GaugeMetricFamily("runpod_pod_age_seconds", "Seconds since the pod was created", labels=["pod_id", "name"])
        for p in pods:
            hw = ((p.get("gpu") or {}).get("id") or (p.get("cpu") or {}).get("id") or "unknown")
            cost.add_metric([p.get("id", ""), p.get("name", ""), p.get("cloud", ""), hw, p.get("status", "")], float(p.get("cost") or 0))
            age.add_metric([p.get("id", ""), p.get("name", "")], _age(p))
        yield cost
        yield age


if __name__ == "__main__":
    REGISTRY.register(RunpodCollector())
    threading.Thread(target=poll_forever, daemon=True).start()
    start_http_server(PORT)
    log.info("serving metrics on :%d, polling %s every %ds (GET only)", PORT, API_BASE, INTERVAL)
    while True:
        time.sleep(3600)
