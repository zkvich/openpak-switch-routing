#!/usr/bin/env python3
"""Minimal connection-test responder for detoured Rustendo on a LAN address.

The Switch connection test expects HTTP 200 with `X-Organization: Nintendo`.
Listens on 8088; iptables REDIRECTs traffic for 192.168.10.43:80 here.
"""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def _reply(self, send_body: bool) -> None:
        body = b"ok"
        self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("X-Organization", "Nintendo")
        self.send_header("Connection", "close")
        self.end_headers()
        if send_body:
            self.wfile.write(body)

    def do_GET(self) -> None:
        self._reply(True)

    def do_HEAD(self) -> None:
        self._reply(False)

    def do_POST(self) -> None:
        length = int(self.headers.get("Content-Length", "0") or 0)
        if length:
            self.rfile.read(min(length, 65536))
        self._reply(True)

    def log_message(self, fmt, *args) -> None:
        print("%s %s" % (self.address_string(), fmt % args), flush=True)


if __name__ == "__main__":
    server = ThreadingHTTPServer(("0.0.0.0", 8088), Handler)
    server.serve_forever()
