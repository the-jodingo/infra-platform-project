"""Tests for the sample service."""

import json
import socket
import threading
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer

import pytest

import main
from main import AppHandler, Metrics


@pytest.fixture(scope="module")
def server():
    srv = ThreadingHTTPServer(("127.0.0.1", 0), AppHandler)
    thread = threading.Thread(target=srv.serve_forever, daemon=True)
    thread.start()
    yield f"http://127.0.0.1:{srv.server_port}"
    srv.shutdown()


def get(url):
    with urllib.request.urlopen(url) as response:
        return response.status, response.read().decode()


def test_health(server):
    status, body = get(f"{server}/health")
    assert status == 200
    assert json.loads(body)["status"] == "healthy"


def test_root(server):
    status, body = get(f"{server}/")
    assert status == 200
    assert "running in" in body


def test_ready_until_shutdown(server):
    status, _ = get(f"{server}/ready")
    assert status == 200
    main.SHUTTING_DOWN.set()
    try:
        with pytest.raises(urllib.error.HTTPError) as exc:
            urllib.request.urlopen(f"{server}/ready")
        assert exc.value.code == 503
    finally:
        main.SHUTTING_DOWN.clear()


def test_unknown_path_404(server):
    with pytest.raises(urllib.error.HTTPError) as exc:
        urllib.request.urlopen(f"{server}/nope")
    assert exc.value.code == 404


def test_query_string_does_not_change_the_route(server):
    status, _ = get(f"{server}/health?source=nlb")
    assert status == 200
    assert get(f"{server}/?utm_source=x")[0] == 200


def test_metrics_count_requests(server):
    get(f"{server}/health")
    status, body = get(f"{server}/metrics")
    assert status == 200
    assert 'http_requests_total{method="GET",path="/health",status="200"}' in body
    assert "# TYPE http_request_duration_seconds histogram" in body
    assert 'app_info{version="' in body


def test_head_has_no_body(server):
    with urllib.request.urlopen(urllib.request.Request(f"{server}/health", method="HEAD")) as response:
        assert response.status == 200
        assert response.read() == b""
    assert 'http_requests_total{method="HEAD",path="/health",status="200"}' in get(f"{server}/metrics")[1]


def test_silent_connection_is_closed(server, monkeypatch):
    monkeypatch.setattr(AppHandler, "timeout", 0.2)
    with socket.create_connection(server.removeprefix("http://").split(":"), timeout=5) as client:
        assert client.recv(1) == b""  # empty: the server hung up


def test_server_header_hides_the_python_version(server):
    with urllib.request.urlopen(f"{server}/health") as response:
        assert "Python" not in response.headers["Server"]


def test_unknown_paths_share_one_label():
    metrics = Metrics()
    metrics.observe("GET", "/wp-admin", 404, 0.001)
    metrics.observe("GET", "/.env", 404, 0.001)
    text = metrics.render()
    assert 'path="other",status="404"} 2' in text
    assert "wp-admin" not in text


def test_histogram_buckets_are_cumulative():
    metrics = Metrics()
    metrics.observe("GET", "/", 200, 0.02)
    text = metrics.render()
    assert 'http_request_duration_seconds_bucket{path="/",le="0.01"} 0' in text
    assert 'http_request_duration_seconds_bucket{path="/",le="0.025"} 1' in text
    assert 'http_request_duration_seconds_bucket{path="/",le="+Inf"} 1' in text
