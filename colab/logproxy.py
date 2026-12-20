#!/usr/bin/env python3
"""Logging proxy between the agent harness and the model tunnel. Standard library only.

Forwards every request to http://127.0.0.1:TUNNEL_PORT unchanged (streaming included) and appends one JSON
line per request to logs/requests-YYYY-MM-DD.jsonl: time, path, status, duration, the request body and the
response. Images inside requests are replaced in the log by their size. Also writes logs/last_request,
a bare timestamp the watchdog uses for its idle stop. Log files are readable by this WSL user only.
"""
import http.client, json, os, re, sys, threading, time
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

def env(name, default):
    path = os.path.expanduser("~/agent-ops/ops.env")
    for line in open(path):
        m = re.match(rf"\s*{name}=([^\s#]+)", line)
        if m: return m.group(1)
    return default

UP_PORT = int(env("TUNNEL_PORT", "8099"))
HOST, PORT = env("PROXY_HOST", "127.0.0.1"), int(env("PROXY_PORT", "4000"))
LOGS = os.path.expanduser("~/agent-ops/logs")
os.makedirs(LOGS, mode=0o700, exist_ok=True)
os.umask(0o077)
lock = threading.Lock()
DATA_URL = re.compile(r"data:image/[a-zA-Z+.-]+;base64,[A-Za-z0-9+/=]+")

def stamp():
    tmp = os.path.join(LOGS, f".last_request.{threading.get_ident()}.tmp")
    try:
        with open(tmp, "w") as f: f.write(str(int(time.time())))
        os.replace(tmp, os.path.join(LOGS, "last_request"))
    except OSError:
        pass

def write(rec):
    day = datetime.now(timezone.utc).strftime("%Y-%m-%d")
    with lock, open(os.path.join(LOGS, f"requests-{day}.jsonl"), "a", encoding="utf-8") as f:
        f.write(json.dumps(rec, ensure_ascii=False) + "\n")

def shrink(text):
    return DATA_URL.sub(lambda m: f"<image {len(m.group(0)) * 3 // 4} bytes>", text)

class Proxy(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def _go(self):
        t0 = time.time()
        if self.command == "POST": stamp()   # only model calls count as activity, not health checks
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        rec = {"ts": datetime.now(timezone.utc).isoformat(timespec="seconds"), "method": self.command,
               "path": self.path, "client": self.client_address[0], "request": shrink(body.decode("utf-8", "replace"))}
        out = []
        try:
            up = http.client.HTTPConnection("127.0.0.1", UP_PORT, timeout=1800)
            hdrs = {k: v for k, v in self.headers.items() if k.lower() not in ("host", "connection", "content-length")}
            up.request(self.command, self.path, body=body or None, headers=hdrs)
            r = up.getresponse()
            self.send_response(r.status)
            for k, v in r.getheaders():
                if k.lower() not in ("transfer-encoding", "connection", "content-length"): self.send_header(k, v)
            self.send_header("Transfer-Encoding", "chunked"); self.send_header("Connection", "close"); self.end_headers()
            while True:
                chunk = r.read1(65536)
                if not chunk: break
                out.append(chunk)
                self.wfile.write(b"%x\r\n%s\r\n" % (len(chunk), chunk)); self.wfile.flush()
            self.wfile.write(b"0\r\n\r\n"); rec["status"] = r.status
        except Exception as e:
            rec["error"] = f"{type(e).__name__}: {e}"
            try: self.send_error(502, "model tunnel unreachable")
            except Exception: pass
        rec["ms"] = int((time.time() - t0) * 1000)
        rec["response"] = shrink(b"".join(out).decode("utf-8", "replace"))
        write(rec)
        if self.command == "POST": stamp()
    do_GET = do_POST = do_PUT = do_DELETE = do_OPTIONS = _go

if __name__ == "__main__":
    srv = ThreadingHTTPServer((HOST, PORT), Proxy)
    print(f"logging proxy on http://{HOST}:{PORT} -> 127.0.0.1:{UP_PORT}, logs in {LOGS}", flush=True)
    srv.serve_forever()
