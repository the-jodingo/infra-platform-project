#!/usr/bin/env python3
"""infra-platform sample service.

A small HTTP service with no third-party dependencies, built to be run and
observed on Kubernetes:

  GET /         plain-text greeting with the environment and version
  GET /health   liveness: the process is up
  GET /ready    readiness: the process accepts traffic (503 while shutting down)
  GET /metrics  Prometheus metrics (request count and latency histogram)

It stops cleanly on SIGTERM, so Kubernetes rolling updates drop no requests.
"""

import json
import logging
import os
import signal
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(os.environ.get("PORT", "8080"))
ENV = os.environ.get("ENVIRONMENT", "development")
VERSION = os.environ.get("APP_VERSION", "dev")

KNOWN_PATHS = {"/", "/health", "/ready", "/metrics"}
BUCKETS = (0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1.0, 2.5)

logging.basicConfig(level=logging.INFO, format="%(message)s")
logger = logging.getLogger("infra-platform")


class Metrics:
    """Thread-safe request counter and latency histogram in Prometheus text format."""

    def __init__(self):
        self._lock = threading.Lock()
        self._requests = {}
        self._buckets = {}
        self._sum = {}
        self._count = {}

    def observe(self, method, path, status, seconds):
        # Unknown paths share one label so a scanner cannot create unlimited series.
        path = path if path in KNOWN_PATHS else "other"
        with self._lock:
            key = (method, path, str(status))
            self._requests[key] = self._requests.get(key, 0) + 1
            counts = self._buckets.setdefault(path, [0] * len(BUCKETS))
            for i, upper in enumerate(BUCKETS):
                if seconds <= upper:
                    counts[i] += 1
            self._sum[path] = self._sum.get(path, 0.0) + seconds
            self._count[path] = self._count.get(path, 0) + 1

    def render(self):
        lines = [
            "# HELP app_info Build information.",
            "# TYPE app_info gauge",
            f'app_info{{version="{VERSION}",environment="{ENV}"}} 1',
            "# HELP http_requests_total Total HTTP requests by method, path, and status.",
            "# TYPE http_requests_total counter",
        ]
        with self._lock:
            for (method, path, status), value in sorted(self._requests.items()):
                lines.append(
                    f'http_requests_total{{method="{method}",path="{path}",status="{status}"}} {value}'
                )
            lines += [
                "# HELP http_request_duration_seconds Request latency in seconds.",
                "# TYPE http_request_duration_seconds histogram",
            ]
            for path in sorted(self._count):
                for upper, value in zip(BUCKETS, self._buckets[path]):
                    lines.append(
                        f'http_request_duration_seconds_bucket{{path="{path}",le="{upper}"}} {value}'
                    )
                lines.append(
                    f'http_request_duration_seconds_bucket{{path="{path}",le="+Inf"}} {self._count[path]}'
                )
                lines.append(f'http_request_duration_seconds_sum{{path="{path}"}} {self._sum[path]:.6f}')
                lines.append(f'http_request_duration_seconds_count{{path="{path}"}} {self._count[path]}')
        return "\n".join(lines) + "\n"


METRICS = Metrics()
SHUTTING_DOWN = threading.Event()


class AppHandler(BaseHTTPRequestHandler):
    # Each connection holds a thread. Without a limit, silent clients could use up all the memory.
    timeout = 10
    server_version = "infra-platform"
    sys_version = ""  # do not show the Python version

    def _send(self, status, body, content_type):
        data = body.encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)
        return status

    def do_GET(self):
        started = time.perf_counter()
        path = self.path.split("?", 1)[0]
        if path == "/health":
            status = self._send(200, json.dumps({"status": "healthy", "service": "infra-platform"}),
                                "application/json")
        elif path == "/ready":
            if SHUTTING_DOWN.is_set():
                status = self._send(503, json.dumps({"status": "shutting down"}), "application/json")
            else:
                status = self._send(200, json.dumps({"status": "ready"}), "application/json")
        elif path == "/metrics":
            status = self._send(200, METRICS.render(), "text/plain; version=0.0.4")
        elif path == "/":
            status = self._send(200, f"infra-platform {VERSION} running in {ENV}\n", "text/plain")
        else:
            status = self._send(404, "not found\n", "text/plain")
        METRICS.observe(self.command, path, status, time.perf_counter() - started)

    do_HEAD = do_GET

    def log_message(self, fmt, *args):
        # One JSON line per request, easy to search in CloudWatch or Loki.
        logger.info(json.dumps({"client": self.client_address[0], "request": self.requestline,
                                "status": args[1] if len(args) > 1 else "", "env": ENV}))


# Kept for older imports in tests and docs.
HealthHandler = AppHandler


def main():
    server = ThreadingHTTPServer(("0.0.0.0", PORT), AppHandler)

    def stop(signum, _frame):
        logger.info(json.dumps({"event": "shutdown", "signal": signum}))
        SHUTTING_DOWN.set()
        threading.Thread(target=server.shutdown, daemon=True).start()

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    logger.info(json.dumps({"event": "start", "port": PORT, "env": ENV, "version": VERSION}))
    server.serve_forever()
    server.server_close()


if __name__ == "__main__":
    main()
