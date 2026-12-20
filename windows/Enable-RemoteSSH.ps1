# Optional: lets VS Code (Remote-SSH) or any SSH client open the sandbox as the agent, inside the same walls.
#   .\windows\Enable-RemoteSSH.ps1            (turn on)      .\windows\Enable-RemoteSSH.ps1 -Off
# Makes a key used only for this (~\.ssh\agent_sandbox_ed25519), registers it, starts sshd on 127.0.0.1:2222,
# and checks a login. Your own ~/.ssh/config is NOT changed: the lines to add are printed.
param([switch]$Off, [string]$Sandbox = 'agent-sandbox')
$ErrorActionPreference = 'Continue'   # wsl/ssh write progress to stderr
if ($Off) { wsl -d $Sandbox -u root -e /usr/local/sbin/sandbox-ctl ssh off; return }
$key = Join-Path $HOME '.ssh\agent_sandbox_ed25519'
$known = Join-Path $HOME '.ssh\agent_sandbox_known_hosts'
New-Item -ItemType Directory -Force (Split-Path $key) | Out-Null
if (-not (Test-Path $key)) { ssh-keygen -q -t ed25519 -N '""' -C agent-sandbox -f $key }
Get-Content "$key.pub" | wsl -d $Sandbox -u root -e /usr/local/sbin/sandbox-ctl ssh key
wsl -d $Sandbox -u root -e /usr/local/sbin/sandbox-ctl ssh on
$who = ssh -i $key -p 2222 -o IdentitiesOnly=yes -o UserKnownHostsFile="$known" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10 agent@127.0.0.1 'echo "$(id -un) in $(ip -o link | wc -l) interface(s)"'
Write-Output "login test: $who"
Write-Output @"

Add this to $HOME\.ssh\config, then in VS Code: Remote-SSH: Connect to Host -> agent-sandbox

Host agent-sandbox
  HostName 127.0.0.1
  Port 2222
  User agent
  IdentityFile $key
  IdentitiesOnly yes
  UserKnownHostsFile $known
"@
