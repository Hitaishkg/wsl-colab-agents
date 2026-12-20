#!/usr/bin/env python3
"""Key proxy: the agent calls an API without ever seeing its key.

The agent sends plain HTTP to http://127.0.0.1:4100/<name>/<path>. The proxy looks up <name> in
/etc/agent-sandbox/secrets.json (readable by root and this proxy only), forwards the request over HTTPS
to that route's upstream, and puts the real key in the route's header. Any header of that name sent by
the agent (a placeholder) is replaced. Responses stream back, so server-sent events work.

  secrets.json: {"openai": {"upstream": "https://api.openai.com", "header": "Authorization",
                            "value": "Bearer sk-..."}}
Manage it with: sandbox-ctl secret set|rm|list. Each call is logged to the egress log (never the key).
"""
import http.client, json, os, threading, time, urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

SECRETS = "/etc/agent-sandbox/secrets.json"
MODE = "/etc/agent-sandbox/mode"
LOG = "/var/log/agent-egress/egress.jsonl"
lock = threading.Lock()
HOP = {"connection", "keep-alive", "proxy-authorization", "proxy-connection", "te", "trailer",
       "transfer-encoding", "upgrade", "host", "content-length", "accept-encoding"}


def log(**rec):
    rec = {"ts": time.strftime("%Y-%m-%dT%H:%M:%S%z"), "via": "key-proxy", **rec}
    with lock, open(LOG, "a") as f:
        f.write(json.dumps(rec) + "\n")


def routes():
    try:
        with open(SECRETS) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def fail(self, code, msg):
        body = (msg + "\n").encode()
        self.send_response(code)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)
        self.close_connection = True

    def go(self):
        t0 = time.time()
        name, _, rest = self.path.lstrip("/").partition("/")
        r = routes().get(name)
        if not r:
            return self.fail(404, f"no key route named '{name}' (sandbox-ctl secret list)")
        try:
            mode = open(MODE).read().strip()
        except OSError:
            mode = "open"
        if mode == "offline":
            log(route=name, verdict="blocked-offline")
            return self.fail(403, "sandbox network is offline")
        u = urllib.parse.urlsplit(r["upstream"])
        if u.scheme != "https" or not u.hostname:
            return self.fail(500, "route upstream must be https://host")
        path = (u.path.rstrip("/") + "/" + rest) if rest or u.path else "/"
        n = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(n) if n else None
        hdr = {k: v for k, v in self.headers.items() if k.lower() not in HOP and k.lower() != r["header"].lower()}
        hdr[r["header"]] = r["value"]
        try:
            c = http.client.HTTPSConnection(u.hostname, u.port or 443, timeout=600)
            c.request(self.command, path, body=body, headers=hdr)
            resp = c.getresponse()
        except OSError as e:
            log(route=name, host=u.hostname, verdict="connect-fail", err=str(e)[:80])
            return self.fail(502, "cannot reach upstream")
        self.send_response(resp.status)
        for k, v in resp.getheaders():
            if k.lower() not in HOP:
                self.send_header(k, v)
        self.send_header("Transfer-Encoding", "chunked")
        self.send_header("Connection", "close")
        self.end_headers()
        down = 0
        while True:
            d = resp.read1(65536)
            if not d:
                break
            down += len(d)
            self.wfile.write(b"%x\r\n%s\r\n" % (len(d), d))
            self.wfile.flush()
        self.wfile.write(b"0\r\n\r\n")
        self.close_connection = True
        log(route=name, host=u.hostname, port=u.port or 443, method=self.command, verdict="ok-key-injected",
            status=resp.status, up=len(body or b""), down=down, secs=round(time.time() - t0, 1))

    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = go


if __name__ == "__main__":
    os.umask(0o022)
    ThreadingHTTPServer(("127.0.0.1", 4100), H).serve_forever()
