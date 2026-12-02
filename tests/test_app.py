#!/usr/bin/env python3
"""Unit tests for the web application (standard library only).

Run:  python3 -m unittest discover -s tests -v
"""

import json
import os
import sys
import threading
import unittest
import urllib.error
import urllib.request
from pathlib import Path

os.environ.update({"SITE_ID": "site-test", "SITE_NAME": "Test Site", "SITE_COLOR": "#123abc"})
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "application"))
import app  # noqa: E402


class AppTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.httpd = app.make_server("127.0.0.1", 0)
        cls.base = f"http://127.0.0.1:{cls.httpd.server_address[1]}"
        threading.Thread(target=cls.httpd.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls):
        cls.httpd.shutdown()
        cls.httpd.server_close()

    def get(self, path, method="GET", headers=None):
        req = urllib.request.Request(self.base + path, method=method, headers=headers or {})
        try:
            with urllib.request.urlopen(req, timeout=5) as r:
                return r.status, dict(r.headers), r.read().decode()
        except urllib.error.HTTPError as e:
            with e:
                return e.code, dict(e.headers), e.read().decode()

    def test_health(self):
        status, headers, body = self.get("/health")
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(body), {"status": "ok", "site_id": "site-test"})
        self.assertEqual(headers["X-Site-Id"], "site-test")

    def test_home_shows_site(self):
        status, headers, body = self.get("/")
        self.assertEqual(status, 200)
        self.assertIn("Test Site", body)
        self.assertIn("text/html", headers["Content-Type"])
        self.assertIn("direct site access", body)

    def test_home_via_proxy_is_escaped(self):
        _, _, body = self.get("/", headers={"X-Forwarded-Via": "<script>x</script>"})
        self.assertNotIn("<script>x", body)
        self.assertIn("&lt;script&gt;", body)

    def test_about(self):
        status, _, body = self.get("/about")
        self.assertEqual(status, 200)
        self.assertIn("About this demonstration", body)

    def test_info(self):
        status, _, body = self.get("/api/info")
        self.assertEqual(status, 200)
        info = json.loads(body)
        self.assertEqual(info["site_id"], "site-test")
        self.assertIn("pod", info)

    def test_static_css(self):
        status, headers, _ = self.get("/static/style.css")
        self.assertEqual(status, 200)
        self.assertIn("text/css", headers["Content-Type"])

    def test_not_found(self):
        status, _, _ = self.get("/nope")
        self.assertEqual(status, 404)

    def test_post_rejected(self):
        status, _, _ = self.get("/health", method="POST")
        self.assertEqual(status, 405)

    def test_security_headers(self):
        _, headers, _ = self.get("/")
        self.assertEqual(headers["X-Content-Type-Options"], "nosniff")
        self.assertIn("default-src 'none'", headers["Content-Security-Policy"])

    def test_invalid_color_rejected(self):
        self.assertEqual(app.SITE_COLOR, "#123abc")


if __name__ == "__main__":
    unittest.main(verbosity=2)
