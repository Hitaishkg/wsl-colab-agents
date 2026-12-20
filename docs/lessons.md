# Lessons from building it

What broke, and why the design looks the way it does.

## 1. Covering `/mnt/wsl` broke DNS in every other distro

`/mnt/wsl` is shared by all WSL distros, and other distros keep their `resolv.conf` there. Mounting a tmpfs over it in the sandbox (to hide it from the agent) propagated to the other distros, because the mount is `shared`. Their `/etc/resolv.conf` symlinks then pointed at nothing, and DNS stopped working.

**Fix:**
- `mount --make-rprivate /mnt/wsl` before covering it.
- `generateResolvConf = false` with a static `/etc/resolv.conf` in the sandbox.

## 2. Firewalling the agent's UID broke the harnesses

The first design let the agent's UID reach only the proxy ports on loopback. But OpenCode's CLI starts its own server on a random localhost port and connects to it, so it failed with `ECONNREFUSED`. Opening loopback ports for the agent would also have opened every other distro's localhost services, because WSL distros share one network stack.

**Fix:** the agent runs in its own network namespace. That gives it a private loopback, where its tools can use any port, and no other interface. Two unix-socket bridges (socat) lead out: one to the egress proxy and one to the model.

## 3. A proxy's firewall can block its own replies

The egress proxy runs as its own user, and a firewall rule on that user rejects private addresses, 127.0.0.0/8 included. That rule also matched the proxy's SYN-ACKs back to clients on loopback, so every connection hung. Accepting traffic from source port 3128 on `lo` first fixed it.

## 4. An allowlist was the wrong default for an agent

A domain allowlist broke installs constantly. For example, Playwright's Chromium redirects to `storage.googleapis.com`, and pip and npm pull from CDNs. The useful boundary turned out to be "public internet yes, private networks no, log everything", plus a monitor that shows bytes sent per site.

## 5. Check what the model's template accepts

Hermes sends `reasoning_effort: "medium"` by default. A Qwen-family chat template accepts only low, high or xhigh, so llama.cpp rejected each first request with HTTP 400 and Hermes retried. It was invisible unless you read the proxy log.

## 6. One SSH session per Colab runtime

`colab ssh` allows one connection at a time, and the tunnel holds it. To run anything else on the runtime, close the tunnel first or use `--force`, which drops the tunnel.

## 7. A "use the other agent" rule needs to be firm

Told "hand coding to OpenCode", Hermes still did a small coding job itself, because it judged it simple. The rule "all code goes to OpenCode, however small; never edit code files yourself" made it delegate.
