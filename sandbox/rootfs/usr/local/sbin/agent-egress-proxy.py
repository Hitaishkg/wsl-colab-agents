#!/usr/bin/env python3
"""Agent egress proxy: lets the agent reach any public site, never private ones, and logs every connection.

Listens on 127.0.0.1:3128 (HTTP proxy, CONNECT and plain http). Refuses destinations that resolve to
loopback, private, link-local or other non-public addresses, so the agent cannot reach this PC, the main
Ubuntu, Windows or the home network through it. One JSON line per connection goes to
/var/log/agent-egress/egress.jsonl: time, host, port, method, verdict, bytes up/down, seconds.
Contents are never logged (HTTPS is end-to-end encrypted anyway).

Policy (root-owned, re-read when changed; set it with: sandbox-ctl net ...):
  /etc/agent-sandbox/mode       open (default) | allowlist | offline
  /etc/agent-sandbox/allowlist  one domain per line; also allows its subdomains (used in allowlist mode)
  /etc/agent-sandbox/denylist   one domain per line; always refused, in any mode
"""
import ipaddress, json, os, socket, threading, time
from socketserver import ThreadingTCPServer, StreamRequestHandler

LOG = "/var/log/agent-egress/egress.jsonl"
POLICY = "/etc/agent-sandbox"
lock = threading.Lock()
_cache = {}


def _read(name, default=""):
    path = os.path.join(POLICY, name)
    try:
        m = os.stat(path).st_mtime
    except OSError:
        return default
    if _cache.get(name, (None,))[0] != m:
        with open(path) as f:
            _cache[name] = (m, f.read())
    return _cache[name][1]


def _domains(name):
    return [l.strip().lower().lstrip("*.").rstrip(".") for l in _read(name).splitlines()
            if l.strip() and not l.lstrip().startswith("#")]


def _match(host, domains):
    h = host.lower().rstrip(".")
    return any(h == d or h.endswith("." + d) for d in domains)


def policy_verdict(host):
    """None if allowed by policy, else the reason it is refused."""
    mode = (_read("mode", "open").strip() or "open").lower()
    if mode == "offline":
        return "blocked-offline"
    if _match(host, _domains("denylist")):
        return "blocked-denylist"
    if mode == "allowlist" and not _match(host, _domains("allowlist")):
        return "blocked-not-allowlisted"
    return None


def log(**rec):
    rec = {"ts": time.strftime("%Y-%m-%dT%H:%M:%S%z"), **rec}
    with lock, open(LOG, "a") as f:
        f.write(json.dumps(rec) + "\n")


def public_addrs(host, port):
    """Resolve and return all addresses, or None if any of them is not public."""
    infos = socket.getaddrinfo(host, port, type=socket.SOCK_STREAM)
    addrs = []
    for fam, _, _, _, sa in infos:
        ip = ipaddress.ip_address(sa[0].split("%")[0])
        if getattr(ip, "ipv4_mapped", None):
            ip = ip.ipv4_mapped
        if not ip.is_global or ip.is_multicast:
            return None, str(ip)
        addrs.append((fam, sa))
    return addrs, None


def pipe(a, b, counter, key):
    try:
        while True:
            d = a.recv(65536)
            if not d:
                break
            b.sendall(d)
            counter[key] += len(d)
    except OSError:
        pass
    finally:
        for s in (a, b):
            try:
                s.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass


class Handler(StreamRequestHandler):
    def handle(self):
        t0 = time.time()
        line = self.rfile.readline(8192).decode("latin-1").strip()
        if not line:
            return
        headers = []
        while True:
            h = self.rfile.readline(8192)
            if h in (b"\r\n", b"\n", b""):
                break
            headers.append(h)
        parts = line.split()
        if len(parts) != 3:
            return self.reply(400, "Bad request")
        method, target, ver = parts
        if method == "CONNECT":
            host, _, port = target.rpartition(":")
            path = None
        else:
            if not target.startswith("http://"):
                return self.reply(400, "Only http:// or CONNECT")
            rest = target[7:]
            hostport, _, path = rest.partition("/")
            path = "/" + path
            host, _, port = hostport.partition(":")
            port = port or "80"
        host = host.strip("[]")
        why = policy_verdict(host)
        if why:
            log(host=host, port=port, method=method, verdict=why)
            return self.reply(403, "Blocked by sandbox policy")
        try:
            port = int(port)
            addrs, bad = public_addrs(host, port)
        except (ValueError, OSError) as e:
            log(host=host, port=str(port), method=method, verdict="dns-fail", err=str(e)[:80])
            return self.reply(502, "Cannot resolve")
        if addrs is None:
            log(host=host, port=port, method=method, verdict="blocked-private", ip=bad)
            return self.reply(403, "Destination not allowed")
        up, err = None, None
        for fam, sa in addrs:  # try each public address in turn (one may be unreachable)
            try:
                up = socket.socket(fam, socket.SOCK_STREAM)
                up.settimeout(10)
                up.connect(sa)
                up.settimeout(None)
                break
            except OSError as e:
                up.close(); up, err = None, e
        if up is None:
            log(host=host, port=port, method=method, verdict="connect-fail", ip=addrs[0][1][0], err=str(err)[:80])
            return self.reply(502, "Cannot connect")
        counter = {"up": 0, "down": 0}
        if method == "CONNECT":
            self.wfile.write(b"HTTP/1.1 200 Connection established\r\n\r\n")
        else:
            keep = [h for h in headers if not h.lower().startswith((b"proxy-", b"connection:"))]
            req = f"{method} {path} {ver}\r\n".encode() + b"".join(keep) + b"Connection: close\r\n\r\n"
            up.sendall(req)
            counter["up"] += len(req)
        t = threading.Thread(target=pipe, args=(self.connection, up, counter, "up"), daemon=True)
        t.start()
        pipe(up, self.connection, counter, "down")
        t.join(5)
        up.close()
        log(host=host, port=port, method=method, verdict="ok", ip=sa[0], up=counter["up"], down=counter["down"],
            secs=round(time.time() - t0, 1))

    def reply(self, code, msg):
        self.wfile.write(f"HTTP/1.1 {code} {msg}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".encode())


class Server(ThreadingTCPServer):
    daemon_threads = True
    allow_reuse_address = True


if __name__ == "__main__":
    os.umask(0o022)
    Server(("127.0.0.1", 3128), Handler).serve_forever()
