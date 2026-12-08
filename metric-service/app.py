"""Synthetic queue-depth service for exercising KEDA scaling (Phase 5).

GET  /metric      -> {"value": N}
POST /metric/{n}  -> sets the value to N (non-negative int) and returns it
GET  /healthz     -> liveness/readiness
In-memory only; the value resets to 0 on restart. Intended to be reachable only
inside the cluster; there is no authentication.
"""
import threading

from fastapi import FastAPI, Path

app = FastAPI(title="caldera-metric-service", docs_url=None, redoc_url=None, openapi_url=None)

_lock = threading.Lock()
_value = 0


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
