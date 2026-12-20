# wsl-agent-sandbox

A sandbox for running autonomous AI coding and research agents on Windows, using only WSL2: no Hyper-V, no Docker, no VM.
That means it works on Windows Home.

The agent gets the open internet and can install its own tools. It can't touch:
- your Windows files,
- your other WSL distros,
- localhost services,
- your home network.

Every connection it makes is logged with bytes sent and received. A live monitor and a kill switch stay in your hands.

It comes with two agent harnesses wired together: [Hermes Agent](https://github.com/NousResearch/hermes-agent) is the front door, and it hands coding work to [OpenCode](https://github.com/anomalyco/opencode). It also includes evals, so you can measure the setup instead of trusting it. An optional module serves the model from an on-demand Colab GPU.

## How it works

```
Windows
 ├─ your normal WSL distro (untouched)
 │    └─ colab/ (optional): Colab GPU ── SSH tunnel ──> 127.0.0.1:8099 ──> logging proxy :4000
 └─ agent-sandbox distro (Ubuntu 24.04)
      ├─ root-owned plumbing (agent can't change it)
      │    ├─ egress proxy :3128: any PUBLIC host; refuses private, loopback, link-local and metadata addresses;
      │    │     logs host, port, bytes up/down per connection
      │    └─ bridges (unix sockets) to :3128 and :4000
      └─ user "agent" (no sudo, root locked), in its OWN network namespace:
           only a loopback interface; the two bridges are its only ways out
           └─ hermes ──delegates code──> opencode
```

The walls, and what each one stops:

| Wall | Stops |
|---|---|
| `/etc/wsl.conf`: automount off, interop off | Reaching C:/D: and launching Windows programs |
| User `agent`: no sudo; root's password locked; `no_new_privs` | Becoming root, including via setuid binaries |
| Own network namespace (`ip netns`) | Reaching other distros' localhost services, the model tunnel, the LAN |
| Egress proxy blocks non-public IPs; a firewall rule on the proxy's own UID backs it up (also covers DNS rebinding) | Using the proxy to reach private or local addresses |
| `/mnt/wsl` covered with a private tmpfs | Reading files other distros share there |
| `iptables` rules on the agent's UID | A second layer if anything runs outside the namespace |

Run `sandbox-check` inside the sandbox at any time. It tests each wall and prints PASS or FAIL.

## What it does not protect against

Read this before trusting it with anything.

- **Kernel exploits.** All WSL distros share one Linux kernel and one VM, so a kernel exploit escapes the sandbox. If you need protection from that, use a real VM.
- **Shared memory cap.** WSL's memory limit (`.wslconfig`) is shared, so a runaway agent can slow your other distros.
- **Data sent to public sites.** The agent can send data to any public site. The monitor shows how much it sent where; it doesn't stop it. Never give the agent your real accounts, keys or personal data.
- **No anonymity.** Traffic leaves from your own IP address.
- **Downloads land on your disk.** Inside the sandbox, but still on your disk. Reset it whenever you like.
- **One sandbox at a time.** WSL distros share one network stack, so two sandboxes would both want port 3128.
- **Anyone on Windows can open a root shell in the sandbox** with `wsl -d agent-sandbox -u root`. The threat model is the agent, not you.

## Quick start

Requirements: Windows 10/11 with WSL2 (`wsl --update`), about 15 GB free disk, PowerShell.

```powershell
git clone https://github.com/Hitaishkg/wsl-agent-sandbox; cd wsl-agent-sandbox
.\windows\New-AgentSandbox.ps1          # creates the distro, locks it down, installs the harnesses, runs sandbox-check
.\windows\Save-Checkpoint.ps1           # clean copy to reset to later
```

Point the harnesses at a model. They call an OpenAI-compatible endpoint at `127.0.0.1:4000/v1`:
- **Colab GPU (optional module).** In your normal WSL distro, run `bash colab/install-ops.sh`, then edit `~/agent-ops/ops.env` and run `~/agent-ops/up.sh`. It starts a runtime, loads the model, opens a private tunnel, and starts the logging proxy and an idle watchdog. Stop it with `~/agent-ops/stop.sh`; the watchdog also stops it after 20 idle minutes. It retries automatically while Colab has no capacity.
- **Any other OpenAI-compatible server** (llama.cpp, vLLM, LM Studio, Ollama) listening on 127.0.0.1:4000 in your normal distro also works.

Use it:

| What | How |
|---|---|
| Open the agent's shell | The `agent-sandbox` tab in Windows Terminal, or `.\windows\agent.ps1`. Then run `hermes`, and give it the whole job. |
| Watch it | `.\windows\monitor.ps1`: processes, every connection, data sent per site, blocked attempts, model request counts (never chat content) |
| Watch an eval live | `.\windows\watch-run.ps1` |
| Stop everything now | `.\windows\kill.ps1`: stops only the sandbox, plus the Colab runtime if used. Never `wsl --shutdown`. |
| Reset | `.\windows\reset-sandbox.ps1`: back to the checkpoint |

## Evals

`evals/` holds 4 deterministic tasks, plus a scorer for each, and a front-door test:

1. Coding fix: 3 planted bugs, and the tests must pass untouched.
2. Web research with real screenshots, plus a blocked private address.
3. Multi-step data analysis, checked against computed answers.
4. Long context: about 140K tokens of logs, where 5 planted findings must survive compaction.

Inside the sandbox, run `bash ~/evals/make_tasks.sh`, then `bash ~/evals/run_all.sh`. `evals/metrics.py` (in your ops distro) gives per-run tokens, max context, compactions and slow prompt re-reads from the logging proxy's log.

Measured results are in [evals/RESULTS.md](evals/RESULTS.md): 8 of 8 passed on a Colab L4.

## Lessons from building it

See [docs/lessons.md](docs/lessons.md). The short version:
- Covering `/mnt/wsl` in one distro breaks DNS in your other distros, unless you make the mount private first.
- Agent harnesses talk to their own servers on random localhost ports, so you can't firewall loopback by UID. Give the agent its own network namespace instead.

## Layout

```
sandbox/     install.sh (root, inside the new distro), rootfs/ (boot, netns, egress proxy, helpers), check.sh
harnesses/   install-harnesses.sh (agent user, pinned versions), opencode.json, Hermes routing rules
colab/       optional on-demand GPU: up/start/stop/watchdog, logging proxy, model settings
evals/       tasks, runner and scorers, metrics, RESULTS.md
windows/     New-AgentSandbox, agent, monitor, watch-run, kill, Save-Checkpoint, reset-sandbox
```

## License

MIT
