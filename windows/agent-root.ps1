# Root-access toggle for the agent, from Windows. OFF by default; auto-revokes (default 30 min).
#   .\windows\agent-root.ps1 apt on          passwordless sudo for the package manager only (no root shell)
#   .\windows\agent-root.ps1 apt on 60        same, for 60 minutes
#   .\windows\agent-root.ps1 full on          full sudo (lets in-distro root mount C: while on)
#   .\windows\agent-root.ps1 apt off          (or: full off)   revoke now
#   .\windows\agent-root.ps1 status
# Changes apply to NEW agent shells, so restart hermes/opencode after switching it on.
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Args2)
$Name = if ($env:AGENT_SANDBOX) { $env:AGENT_SANDBOX } else { 'agent-sandbox' }
if (-not $Args2) { $Args2 = @('status') }
wsl -d $Name -u root -- /usr/local/sbin/sandbox-ctl root @Args2
