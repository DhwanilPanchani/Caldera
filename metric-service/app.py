"""Synthetic queue-depth service for exercising KEDA scaling (Phase 5).

GET  /metric      -> {"value": N}
POST /metric/{n}  -> sets the value to N (non-negative int) and returns it
GET  /healthz     -> liveness/readiness
GET  /metrics     -> Prometheus exposition (gauge caldera_queue_depth)
In-memory only; the value resets to 0 on restart. Intended to be reachable only
inside the cluster; there is no authentication.
"""
import threading

from fastapi import FastAPI, Path, Response
from prometheus_client import CONTENT_TYPE_LATEST, Gauge, generate_latest

app = FastAPI(title="caldera-metric-service", docs_url=None, redoc_url=None, openapi_url=None)

_lock = threading.Lock()
_value = 0

# Reads the live value on every scrape, so it can never drift from GET /metric.
_depth = Gauge("caldera_queue_depth", "Synthetic queue depth that drives the KEDA ScaledObject")
_depth.set_function(lambda: _value)


@app.get("/metric")
def get_metric():
    with _lock:
        return {"value": _value}


@app.post("/metric/{n}")
def set_metric(n: int = Path(ge=0, le=1_000_000)):
    global _value
    with _lock:
        _value = n
        return {"value": _value}


@app.get("/healthz")
def healthz():
    return {"status": "ok"}


@app.get("/metrics")
def metrics():
    return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)
