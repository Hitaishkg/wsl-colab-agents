#!/usr/bin/env bash
# Tests the owner controls (sandbox-ctl) end to end. Run as ROOT inside the sandbox:  bash test-features.sh
# It changes settings while it runs and puts every one back at the end. Needs internet.
set -u
A() { /usr/local/sbin/agent-enter -c "$1" 2>/dev/null; }          # run as the agent, inside its walls
code() { A "curl -s -o /dev/null -w '%{http_code}' -m 15 $1"; }
ok() { echo "PASS  $1"; P=$((P+1)); }; bad() { echo "FAIL  $1"; F=$((F+1)); }; P=0; F=0
C=/etc/agent-sandbox; cp -a $C /tmp/ctl-backup
ctl() { /usr/local/sbin/sandbox-ctl "$@" >/dev/null; }

echo "-- network modes"
ctl net allowlist; ctl allow example.com
[ "$(code https://example.com)" = 200 ] && ok "allowlist: listed domain works" || bad "allowlist: listed domain blocked"
[ "$(code https://www.wikipedia.org)" = 000 ] && ok "allowlist: other domain refused" || bad "allowlist: other domain reachable"
grep -q '"verdict": "blocked-not-allowlisted"' /var/log/agent-egress/egress.jsonl && ok "allowlist refusals are logged" || bad "allowlist refusal not logged"
ctl net offline
[ "$(code https://example.com)" = 000 ] && ok "offline: nothing reachable" || bad "offline: example.com reachable"
ctl net open; ctl deny example.com
[ "$(code https://example.com)" = 000 ] && ok "denylist blocks in open mode" || bad "denylist ignored"
[ "$(code https://www.wikipedia.org)" = 200 ] && ok "open mode: other sites work" || bad "open mode broken"
ctl undeny example.com
A "test -w $C/mode || test -w $C/allowlist" && bad "agent can change the network policy" || ok "agent cannot change the network policy"

echo "-- key proxy"
echo "TEST-SECRET-123" | ctl secret set echo https://postman-echo.com Authorization "Bearer "
out=$(A "curl -s -m 20 -H 'Authorization: Bearer PLACEHOLDER' http://127.0.0.1:4100/echo/headers")
echo "$out" | grep -q "TEST-SECRET-123" && ok "key proxy injects the real key upstream" || bad "key not injected: ${out:0:120}"
echo "$out" | grep -q "PLACEHOLDER" && bad "placeholder leaked upstream" || ok "agent's placeholder is replaced"
A "cat $C/secrets.json" >/dev/null 2>&1 && bad "agent can read the secrets file" || ok "agent cannot read the secrets file"
A "env | grep -q TEST-SECRET" && bad "secret in agent's environment" || ok "secret not in agent's environment"
grep -q "TEST-SECRET" /var/log/agent-egress/egress.jsonl && bad "secret written to the log" || ok "secret never logged"
[ "$(A "curl -s -o /dev/null -w '%{http_code}' -m 10 http://127.0.0.1:4100/nope/x")" = 404 ] && ok "unknown key route refused" || bad "unknown route not refused"
ctl secret rm echo

echo "-- shared Windows folder"
WIN=$(mktemp -d /tmp/share-XXXX)  # a Linux path stands in for the test; drvfs is checked separately below
if mount -t drvfs 'C:\Windows\Web' /mnt/drvfs-probe -o ro 2>/dev/null || { mkdir -p /mnt/drvfs-probe && mount -t drvfs 'C:\Windows\Web' /mnt/drvfs-probe -o ro 2>/dev/null; }; then
  umount /mnt/drvfs-probe; rmdir /mnt/drvfs-probe
  ctl share 'C:\Windows\Web' web ro
  A "ls /shared/web | head -1" | grep -q . && ok "ro share visible to the agent" || bad "ro share not visible"
  A "touch /shared/web/x" && bad "agent can write a ro share" || ok "ro share is read-only"
  A "ls /mnt/c" | grep -q . && bad "sharing exposed /mnt/c" || ok "only the shared folder is visible, not C:"
  ctl unshare web
  mountpoint -q /shared/web && bad "unshare left it mounted" || ok "unshare removes it"
else bad "drvfs mount not available"; fi
rmdir "$WIN"

echo "-- port bridges"
setsid python3 -m http.server 18080 --bind 127.0.0.1 --directory /tmp >/dev/null 2>&1 & HP=$!
sleep 1
[ "$(A "curl -s -o /dev/null -w '%{http_code}' -m 5 --noproxy '*' http://127.0.0.1:18080/")" = 000 ] && ok "host port closed by default" || bad "host port reachable without bridge"
ctl port in 18080
[ "$(A "curl -s -o /dev/null -w '%{http_code}' -m 5 --noproxy '*' http://127.0.0.1:18080/")" = 200 ] && ok "port in: agent reaches that port only" || bad "port in failed"
[ "$(A "curl -s -o /dev/null -w '%{http_code}' -m 5 --noproxy '*' http://127.0.0.1:22/")" = 000 ] && ok "other ports still closed" || bad "other port reachable"
ctl port rm 18080; kill $HP 2>/dev/null
[ "$(A "curl -s -o /dev/null -w '%{http_code}' -m 5 --noproxy '*' http://127.0.0.1:18080/")" = 000 ] && ok "port rm closes it" || bad "port still open after rm"
A "setsid python3 -m http.server 18081 --bind 127.0.0.1 >/dev/null 2>&1 & sleep 1"; sleep 1
ctl port out 18081
[ "$(curl -s -o /dev/null -w '%{http_code}' -m 5 http://127.0.0.1:18081/)" = 200 ] && ok "port out: agent's server visible outside" || bad "port out failed"
ctl port rm 18081; pkill -u agent -f "http.server 18081"

echo "-- CPU and RAM limits"
ctl limits 256M 1
m=$(A "cat /proc/self/cgroup")
lim=$(cat /sys/fs/cgroup/agent-sandbox/memory.max 2>/dev/null)
echo "$m" | grep -q agent-sandbox && [ "$lim" = 268435456 ] && ok "agent shell runs in a 256M / 1 CPU cgroup" || bad "limits not applied ($m, $lim)"
A "python3 -c 'b=bytearray(400*1024*1024)'" >/dev/null 2>&1 && bad "agent exceeded the memory limit" || ok "agent killed when it exceeds memory"
A "echo $$ > /sys/fs/cgroup/agent-sandbox/memory.max" 2>/dev/null && bad "agent can raise its limit" || ok "agent cannot change its limits"
ctl limits off

echo "-- project round trip"
rm -rf /home/agent/projects/rt-test; T=$(mktemp -d); git -C $T init -q -b main; echo a > $T/f; git -C $T add f; git -C $T -c user.name=t -c user.email=t@t commit -qm one
git -C $T bundle create /tmp/rt.bundle main 2>/dev/null
/usr/local/sbin/sandbox-ctl project-in rt-test main < /tmp/rt.bundle >/dev/null && ok "project copied in" || bad "project-in failed"
A "cd projects/rt-test && echo b >> f && echo new > g && git add f && git commit -qm two && echo c >> f"
/usr/local/sbin/sandbox-ctl project-out rt-test patch 2>/dev/null > /tmp/rt.patch
grep -q "^+new" /tmp/rt.patch && grep -q "Subject: \[PATCH 1/2\] two" /tmp/rt.patch && ok "patch has commits and uncommitted work" || bad "patch incomplete"
/usr/local/sbin/sandbox-ctl project-out rt-test bundle 2>/dev/null > /tmp/rt-out.bundle
git -C $T fetch -q /tmp/rt-out.bundle +review-out:refs/heads/agent/rt-test && [ "$(git -C $T show agent/rt-test:g)" = new ] && ok "bundle fetches into a review branch" || bad "bundle fetch failed"
A "cd projects/rt-test && git status --porcelain" | grep -q "^ M f" && ok "agent's working tree left as it was" || bad "agent's tree changed"
rm -rf $T /tmp/rt.bundle /tmp/rt.patch /tmp/rt-out.bundle /home/agent/projects/rt-test

echo "-- root access toggle"
ctl root off
[ "$(A "sudo -n true 2>/dev/null && echo Y || echo N")" = N ] && ok "no sudo when root access is off" || bad "agent has sudo while off"
ctl root apt on 30
[ "$(A "sudo -n apt-get --version >/dev/null 2>&1 && echo Y || echo N")" = Y ] && ok "apt mode: package-manager sudo works" || bad "apt mode: apt sudo failed"
[ "$(A "sudo -n bash -c id >/dev/null 2>&1 && echo Y || echo N")" = N ] && ok "apt mode: a general root shell is refused" || bad "apt mode: got a root shell"
/usr/local/sbin/sandbox-ctl root status | grep -q "auto-revoke : timer active" && ok "apt mode: auto-revoke timer is armed" || bad "auto-revoke timer not armed"
ctl root full on 30
before=$(grep -c '"verdict": "blocked-private"' /var/log/agent-egress/egress.jsonl)
A "curl -s -o /dev/null -m 8 http://10.0.0.1 || true" >/dev/null 2>&1
[ "$(grep -c '"verdict": "blocked-private"' /var/log/agent-egress/egress.jsonl)" -gt "$before" ] && ok "full mode: egress proxy still blocks a private address" || bad "full mode: private address not blocked"
rc=$(A "sudo -n bash -c 'curl -s -m 6 https://example.com >/dev/null 2>&1; echo \$?'" | tr -cd '0-9')
[ -n "$rc" ] && [ "$rc" != 0 ] && ok "full mode: even in-distro root cannot bypass the proxy" || bad "full mode: root reached the internet directly (rc=$rc)"
ctl root off
[ "$(A "sudo -n true 2>/dev/null && echo Y || echo N")" = N ] && ok "'root off' revokes sudo" || bad "sudo still works after off"
[ -f /etc/sudoers.d/agent-root ] && bad "sudoers file left behind after off" || ok "sudoers grant removed after off"

rm -rf $C && cp -a /tmp/ctl-backup $C && rm -rf /tmp/ctl-backup; /usr/local/sbin/sandbox-ctl root off >/dev/null 2>&1
echo; echo "feature tests: $P passed, $F failed"
[ $F = 0 ]
