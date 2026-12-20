# Strict mode switch. ON: the agent reaches only allowlisted domains; everything else is refused and logged,
# with no prompt to anyone. OFF (default): any public site, logged.
#   .\windows\agent-strict.ps1 on | off | status        Edit the list: .\windows\sandbox.ps1 allow <domain>
param([ValidateSet('on', 'off', 'status')][string]$State = 'status', [string]$Sandbox = 'agent-sandbox')
wsl -d $Sandbox -u root -e /usr/local/sbin/sandbox-ctl strict $State
