#!/usr/bin/env python3
"""Aegis multi-site demo web application.

A deliberately small, dependency-free (standard library only) web service that
is deployed identically to Site A and Site B. Each copy is told which site it
belongs to through environment variables, so a user (or a test script) can see
exactly which site answered a request.

Endpoints
---------
/             Main page: application name and the site that served the request
/about        Status/about page explaining the high-availability demonstration
/health       Health endpoint used by Kubernetes probes and HAProxy (JSON)
/api/info     Machine-readable site information (JSON) used by the tests
/static/...   Stylesheet
"""

from __future__ import annotations

import html
import json
import logging
import os
import signal
import socket
import sys
import threading
import time
from datetime import datetime, timezone
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

APP_NAME = "Aegis Multi-Site HA Platform"
APP_VERSION = os.environ.get("APP_VERSION", "1.0.1")
SITE_ID = os.environ.get("SITE_ID", "site-local")
SITE_NAME = os.environ.get("SITE_NAME", "Local Development")
SITE_SUBNET = os.environ.get("SITE_SUBNET", "n/a")
SITE_ENDPOINT = os.environ.get("SITE_ENDPOINT", "n/a")
SITE_COLOR = os.environ.get("SITE_COLOR", "#4b5563")
POD_NAME = os.environ.get("POD_NAME", socket.gethostname())
NODE_NAME = os.environ.get("NODE_NAME", "n/a")
LISTEN_HOST = os.environ.get("LISTEN_HOST", "0.0.0.0")
LISTEN_PORT = int(os.environ.get("LISTEN_PORT", "8080"))
STATIC_DIR = Path(__file__).resolve().parent / "static"
STARTED_AT = time.time()

# Only a hex colour is accepted for the accent colour; anything else falls back
# to grey. This keeps the value safe to place inside a style attribute.
if not (len(SITE_COLOR) in (4, 7) and SITE_COLOR.startswith("#")
        and all(c in "0123456789abcdefABCDEF" for c in SITE_COLOR[1:])):
    SITE_COLOR = "#4b5563"

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s site=" + SITE_ID + " %(message)s",
    stream=sys.stdout,
)
log = logging.getLogger("aegis")


def site_info() -> dict:
    """Information describing the instance that is answering."""
    return {
        "application": APP_NAME,
        "version": APP_VERSION,
        "site_id": SITE_ID,
        "site_name": SITE_NAME,
        "site_subnet": SITE_SUBNET,
        "site_endpoint": SITE_ENDPOINT,
        "pod": POD_NAME,
        "node": NODE_NAME,
        "uptime_seconds": round(time.time() - STARTED_AT, 1),
        "time_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
    }


def page(title: str, body: str, proxy: str) -> bytes:
    """Wrap page content in the shared HTML layout."""
    e = html.escape
    via = (f'<span class="pill">via front-end proxy: {e(proxy)}</span>'
           if proxy else '<span class="pill muted">direct site access (no proxy)</span>')
    doc = f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{e(title)} · {e(APP_NAME)}</title>
<link rel="stylesheet" href="/static/style.css">
</head>
<body style="--site:{SITE_COLOR}">
<header>
  <div class="brand">{e(APP_NAME)}</div>
  <nav><a href="/">Home</a><a href="/about">About &amp; status</a><a href="/health">/health</a><a href="/api/info">/api/info</a></nav>
</header>
<main>
{body}
<p class="foot">{via} <span class="pill muted">v{e(APP_VERSION)}</span></p>
</main>
</body>
</html>"""
    return doc.encode("utf-8")


def home_body() -> str:
    e = html.escape
    i = site_info()
    return f"""
<section class="hero">
  <p class="eyebrow">This request was served by</p>
  <h1 class="site">{e(i['site_name'])}</h1>
  <p class="siteid">{e(i['site_id'])}</p>
</section>
<section class="grid">
  <div class="card"><h3>Site subnet</h3><p>{e(i['site_subnet'])}</p></div>
  <div class="card"><h3>Site endpoint</h3><p>{e(i['site_endpoint'])}</p></div>
  <div class="card"><h3>Pod</h3><p>{e(i['pod'])}</p></div>
  <div class="card"><h3>Kubernetes node</h3><p>{e(i['node'])}</p></div>
  <div class="card"><h3>Server time (UTC)</h3><p>{e(i['time_utc'])}</p></div>
  <div class="card"><h3>Uptime</h3><p>{i['uptime_seconds']} s</p></div>
</section>
<p class="hint">Refresh this page while Site A is failed and recovered to watch the front-end proxy switch sites.</p>
"""


def about_body() -> str:
    e = html.escape
    return f"""
<h1>About this demonstration</h1>
<p>This application runs as two equivalent copies: one in <b>Site A</b>
(172.16.10.0/24) and one in <b>Site B</b> (172.16.20.0/24). Both sites are
Kubernetes namespaces on a K3s cluster, each with its own logical network
interface, subnet, site endpoint, resource quota and network policy.</p>
<p>An HAProxy front end checks <code>/health</code> on both sites every two seconds.
Site A is the primary. If Site A stops answering, HAProxy marks it down and sends
users to Site B. When Site A is healthy again, traffic automatically fails back.</p>
<h2>This instance</h2>
<table>
<tr><th>Site</th><td>{e(SITE_NAME)} ({e(SITE_ID)})</td></tr>
<tr><th>Subnet</th><td>{e(SITE_SUBNET)}</td></tr>
<tr><th>Site endpoint</th><td>{e(SITE_ENDPOINT)}</td></tr>
<tr><th>Pod</th><td>{e(POD_NAME)}</td></tr>
<tr><th>Version</th><td>{e(APP_VERSION)}</td></tr>
<tr><th>Health</th><td>healthy</td></tr>
</table>
<h2>Honest scope</h2>
<p>Both sites run on one VMware virtual machine, so they share one physical
failure domain. The lab proves workload- and site-network-level failover, not
survival of a real data-centre outage.</p>
"""


class Handler(BaseHTTPRequestHandler):
    server_version = "aegis/" + APP_VERSION
    sys_version = ""

    def log_message(self, fmt: str, *args) -> None:  # route access logs to logging
        if self.path != "/health":  # health checks every 2 s would flood the log
            log.info("%s %s", self.address_string(), fmt % args)

    def _send(self, status: int, body: bytes, ctype: str, cache: bool = False) -> None:
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("X-Site-Id", SITE_ID)
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Content-Security-Policy",
                         "default-src 'none'; style-src 'self' 'unsafe-inline'; img-src 'self'")
        self.send_header("Cache-Control", "public, max-age=300" if cache else "no-store")
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def _json(self, status: int, data: dict) -> None:
        self._send(status, (json.dumps(data, indent=2) + "\n").encode(), "application/json")

    def do_HEAD(self) -> None:  # noqa: N802 (stdlib naming)
        self.do_GET()

    def do_GET(self) -> None:  # noqa: N802
        path = self.path.split("?", 1)[0]
        proxy = self.headers.get("X-Forwarded-Via", "")
        if path == "/health":
            self._json(HTTPStatus.OK, {"status": "ok", "site_id": SITE_ID})
        elif path == "/api/info":
            self._json(HTTPStatus.OK, site_info())
        elif path == "/":
            self._send(HTTPStatus.OK, page("Home", home_body(), proxy), "text/html; charset=utf-8")
        elif path == "/about":
            self._send(HTTPStatus.OK, page("About", about_body(), proxy), "text/html; charset=utf-8")
        elif path == "/static/style.css":
            try:
                css = (STATIC_DIR / "style.css").read_bytes()
            except OSError:
                self._json(HTTPStatus.NOT_FOUND, {"error": "not found"})
                return
            self._send(HTTPStatus.OK, css, "text/css; charset=utf-8", cache=True)
        else:
            self._json(HTTPStatus.NOT_FOUND, {"error": "not found", "path": path})

    def _reject(self) -> None:
        self._json(HTTPStatus.METHOD_NOT_ALLOWED, {"error": "method not allowed"})

    do_POST = do_PUT = do_DELETE = do_PATCH = _reject  # read-only service


def make_server(host: str = LISTEN_HOST, port: int = LISTEN_PORT) -> ThreadingHTTPServer:
    ThreadingHTTPServer.daemon_threads = True
    return ThreadingHTTPServer((host, port), Handler)


def main() -> None:
    httpd = make_server()

    def stop(signum, _frame):
        log.info("received signal %s, shutting down", signum)
        threading.Thread(target=httpd.shutdown, daemon=True).start()

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    log.info("%s v%s listening on %s:%s as %s", APP_NAME, APP_VERSION, LISTEN_HOST, LISTEN_PORT, SITE_NAME)
    httpd.serve_forever()
    httpd.server_close()


if __name__ == "__main__":
    main()
