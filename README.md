# wsl-colab-agents

Run autonomous AI agents on a Windows laptop against an open model served from a Colab GPU, and measure how they do.

What's in it:
- **A sandbox:** a separate, locked-down WSL2 distro. The agent gets the open internet but none of your Windows files, other distros, localhost services or home network. Every connection is logged.
- **Two harnesses wired together:** [Hermes Agent](https://github.com/NousResearch/hermes-agent) is the front door, and it hands coding work to [OpenCode](https://github.com/anomalyco/opencode).
- **An on-demand model:** any GGUF model served by llama.cpp on a Colab GPU, through a private SSH tunnel and a logging proxy, with an idle watchdog.
- **Evals:** 4 deterministic tasks plus a hand-off test, with measured results ([evals/RESULTS.md](evals/RESULTS.md)).

It's a personal setup made shareable, not a product. If parts of it are useful to you, take them.

## How it works

```
Windows
 ├─ your normal WSL distro (untouched)
 │    └─ colab/ (optional): Colab GPU ── SSH tunnel ──> 127.0.0.1:8099 ──> logging proxy :4000
 └─ agent-sandbox distro (Ubuntu 24.04)
      ├─ root-owned plumbing (the agent can't change it)
      │    ├─ egress proxy :3128   public hosts only; open, allowlist or offline mode; logs bytes per connection
      │    ├─ key proxy :4100      adds API keys the agent never sees
      │    └─ bridges (unix sockets) to :3128, :4000, :4100 and any port you open
      └─ user "agent" (no sudo, root locked, no_new_privs), in its OWN network namespace:
           only a loopback interface; the bridges are its only ways out
           └─ hermes ──delegates code──> opencode
```

The walls, and what each one stops:

| Wall | Stops |
|---|---|
| `/etc/wsl.conf`: automount off, interop off | Reaching C:/D: and launching Windows programs |
| User `agent`: no sudo, root's password locked, `no_new_privs` | Becoming root, including via setuid programs |
| Own network namespace (`ip netns`) | Reaching other distros' localhost services, the model tunnel, the LAN |
| Egress proxy refuses non-public IPs; a firewall rule on the proxy's own user backs it up (covers DNS rebinding too) | Using the proxy to reach private or local addresses |
| `/mnt/wsl` covered with a private tmpfs | Reading files other distros share there |
| Policy, secrets and limits are root-owned | The agent changing its own rules |
| `iptables` rules on the agent's user | A second layer if anything runs outside the namespace |

`sandbox-check` (inside the sandbox, as the agent) tests each wall: 22 checks. `sandbox-test-features` (as root) tests every owner control end to end: 37 checks.

## Owner controls

All of these are root-only. From Windows use `.\windows\sandbox.ps1 <command>`; inside the sandbox as root, use `sandbox-ctl <command>`. Settings survive restarts.

| Control | Command | Notes |
|---|---|---|
| Strict mode | `.\windows\agent-strict.ps1 on\|off\|status` (or `agent-strict` in your normal distro) | On: only allowlisted domains; everything else is refused and logged, with no prompts. Off (default): any public site. The monitor shows which mode is on. A starter allowlist covers GitHub, PyPI, npm, crates, Hugging Face and DuckDuckGo. |
| Edit lists | `sandbox.ps1 allow\|unallow\|deny\|undeny <domain>` | The denylist applies in every mode |
| Offline | `sandbox.ps1 net offline` | Nothing goes out; `net open` to undo |
| API keys | `sandbox.ps1 secret set openai https://api.openai.com Authorization "Bearer "` | Prompts for the key, hidden. The agent calls `http://127.0.0.1:4100/openai/...` with any placeholder, and the proxy adds the real key. The agent can't read it, and it's never logged. |
| Share a folder | `sandbox.ps1 share C:\data data ro` | Mounted at `/shared/data`, read-only by default (`rw` to allow writes) |
| Project in and out | `.\windows\Push-Project.ps1 -Path C:\code\app`, then `.\windows\Pull-Project.ps1 -Name app -Path C:\code\app` | Only commits travel (git bundles). The agent's work comes back as a `.patch` and a branch `agent/app` for you to review. Nothing is merged for you, and no agent hooks run on Windows. |
| Open a port | `sandbox.ps1 port in 11434` / `port out 3000` | `in`: the agent can reach that one port (for example Ollama). `out`: its dev server shows on Windows at `localhost:3000`. |
| CPU and RAM | `sandbox.ps1 limits 6G 4` | A cgroup for the agent's shells. The agent is killed if it exceeds the memory limit. Applies to new shells. |
| VS Code | `.\windows\Enable-RemoteSSH.ps1` | Remote-SSH to `agent@127.0.0.1:2222`, key only. sshd runs inside the agent's namespace, with `no_new_privs`. Your `~/.ssh/config` isn't changed: the lines to add are printed. CPU/RAM limits don't apply to SSH sessions. |
| Prompts | `.\windows\agent-approvals.ps1 on\|off\|status` | Whether the harnesses ask before running commands. Hermes's hardline blocklist and the deny rules for sending mail or posting by command apply either way; mail sent through a browser isn't covered. The walls are the security; prompts are a convenience. The agent owns its config files, so it could change this itself. |
| Root access | `.\windows\agent-root.ps1 apt\|full on [minutes]\|off\|status` | Off by default. `apt`: passwordless sudo for the package manager only (`apt`/`apt-get`/`dpkg`), no general root shell, so the drive and interop walls stay intact. `full`: full sudo, for when you want the agent to install or configure freely. Both auto-revoke (default 30 min) and every grant/revoke is logged; the monitor shows the current state. Controlled only from the root side (Windows / your main distro); the agent cannot grant itself root. Applies to **new** agent shells, so restart `hermes`/`opencode` after switching it on. **Full mode opens the drive wall:** while it is on, in-distro root can mount your `C:` drive and re-enable Windows interop. The external egress proxy still contains all network either way (the agent stays in its namespace, whose only way out is the logged proxy), and in full mode the agent can cancel its own auto-revoke, so turn it off yourself when done. |

Not included: containers inside the sandbox. Rootless Podman needs a setuid helper that `no_new_privs` blocks, and its fallback mode fails on WSL's cgroup setup. Making it work would mean loosening a wall.

## What it does not protect against

Read this before trusting it with anything.

- **Kernel exploits.** All WSL distros share one Linux kernel and one VM, so a kernel exploit escapes the sandbox. If you need protection from that, use a real VM.
- **Shared memory cap.** WSL's memory limit is shared across distros. Use `limits` to keep the agent under it.
- **Data sent to public sites.** In open mode the agent can send data to any public site. The monitor shows how much went where, but it doesn't stop it. Use strict mode, and never give the agent your real accounts, keys or personal data.
- **Full root mode opens the drive wall.** `agent-root full on` lets in-distro root mount your `C:` drive and re-enable interop while it is on. Use `apt` mode when you only need package installs, keep the window short, and pair it with strict mode. Network stays contained by the egress proxy in both modes.
- **No anonymity.** Traffic leaves from your own IP address.
- **One sandbox at a time.** WSL distros share one network stack.
- **Anyone on Windows can open a root shell in it** (`wsl -d agent-sandbox -u root`). The threat model is the agent, not you.

## Quick start

Requirements: Windows 10/11 with WSL2 (`wsl --update`), about 15 GB of free disk, and PowerShell.

```powershell
git clone https://github.com/Hitaishkg/wsl-colab-agents; cd wsl-colab-agents
.\windows\New-AgentSandbox.ps1          # creates the distro, locks it down, installs the harnesses, runs sandbox-check
.\windows\Save-Checkpoint.ps1           # clean copy to reset to later
```

The harnesses call an OpenAI-compatible endpoint at `127.0.0.1:4000/v1`, which you can serve two ways:
- **Colab GPU (optional module).** In your normal WSL distro:
  1. Run `bash colab/install-ops.sh`.
  2. Pick the GPU and model in `~/agent-ops/ops.env`.
  3. Run `~/agent-ops/up.sh`. It starts a runtime, loads the model, opens a private tunnel, and starts the logging proxy and an idle watchdog. It retries while Colab has no capacity.

  `~/agent-ops/stop.sh` stops it, and the watchdog does too after 20 idle minutes.
- **Any other OpenAI-compatible server** (llama.cpp, vLLM, LM Studio, Ollama) listening on 127.0.0.1:4000 in your normal distro.

| What | How |
|---|---|
| Open the agent's shell | The `agent-sandbox` tab in Windows Terminal, or `.\windows\agent.ps1`. Then run `hermes` and give it the whole job. |
| Watch it | `.\windows\monitor.ps1`: network mode, processes, every connection, data sent per site, blocked attempts, model request counts (never chat content) |
| Watch an eval live | `.\windows\watch-run.ps1` |
| Stop everything now | `.\windows\kill.ps1`: stops only the sandbox, plus the Colab runtime if used. Never `wsl --shutdown`. |
| Reset | `.\windows\reset-sandbox.ps1`: back to the checkpoint |

## Evals

`evals/` holds 4 deterministic tasks with a scorer each, plus a front-door test:

1. Coding fix: 3 planted bugs; the tests must pass untouched.
2. Web research with real screenshots, plus a blocked private address.
3. Multi-step data analysis, checked against computed answers.
4. Long context: about 140K tokens of logs, where 5 planted findings must survive compaction.

The front-door test gives Hermes alone a research-plus-code job and scores three things: whether it handed the coding to OpenCode, whether the offline tests pass, and whether the tool works live.

To run them, inside the sandbox run `bash ~/evals/make_tasks.sh`, then `bash ~/evals/run_all.sh 1 3` (3 rounds). For per-run tokens, context size, compactions and slow prompt re-reads from the logging proxy's log, use `evals/metrics.py` in your ops distro. Results: [evals/RESULTS.md](evals/RESULTS.md): 24 of 24 task runs and every front-door run passed. `evals/summarise.py` builds the table from your own runs. `evals/refusal-bench/` holds a small probe of ordinary security-learning questions that records only answered or refused.

## Related work

Similar projects worth knowing, and how this one differs:

- [Thorup/wsl-agent-sandbox](https://github.com/Thorup/wsl-agent-sandbox): a more complete hardened WSL2 sandbox, with Docker through a policy proxy, secrets, shared folders and IDE setup. Ours puts the agent in its own network namespace instead of filtering by user, logs bytes per connection, and adds the model module and evals.
- [navikt/cplt](https://github.com/navikt/cplt): a kernel-level sandbox (Landlock, seccomp) for many agent CLIs, with git guards and per-repo policy. It runs on Windows through WSL2. Ours isolates a whole distro rather than wrapping one command.
- [pisinger/wslc-agent-sandbox](https://github.com/pisinger/wslc-agent-sandbox): OpenCode in WSL containers, with a Squid allowlist, an API-key proxy and an egress monitor. Ours uses a plain WSL distro and no containers.
- [BurakErguvn/colab-serve](https://github.com/BurakErguvn/colab-serve): a scale-to-zero OpenAI-compatible server on Colab GPUs, with automatic GPU tiering. Our Colab module is simpler (one GPU, started by hand, idle watchdog), logs every request, and is wired to the sandbox and evals.
- [Claude Code's sandbox](https://code.claude.com/docs/en/sandboxing): bubblewrap plus a filtering proxy in a separate network namespace, also on WSL2, for Claude Code's own commands. Ours contains any harness and everything it starts.

## Lessons from building it

See [docs/lessons.md](docs/lessons.md). The short version:
- Covering `/mnt/wsl` in one distro breaks DNS in your other distros, unless you make the mount private first.
- Agent harnesses talk to their own servers on random localhost ports, so you can't firewall loopback by user. Give the agent its own network namespace instead.

## Layout

```
sandbox/     install.sh (root, inside the new distro), rootfs/ (boot, netns, proxies, sandbox-ctl), check.sh, test-features.sh
harnesses/   install-harnesses.sh (agent user, pinned versions), opencode.json, Hermes routing rules
colab/       optional on-demand GPU: up/start/stop/watchdog, logging proxy, model settings, agent-strict
evals/       tasks, runner and scorers, front-door test, metrics, RESULTS.md
windows/     New-AgentSandbox, agent, sandbox, agent-strict, agent-approvals, agent-root, Push/Pull-Project, Enable-RemoteSSH,
             monitor, watch-run, kill, Save-Checkpoint, reset-sandbox
```

## License

MIT
