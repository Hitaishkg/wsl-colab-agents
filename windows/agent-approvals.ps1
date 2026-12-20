# Harness prompts before commands. OFF: Hermes and OpenCode run commands without asking (Hermes's built-in
# hardline blocklist and the deny rules for sending mail or posting by command still apply). ON: they ask first.
# The sandbox walls are the security either way; prompts are a convenience you choose.
#   .\windows\agent-approvals.ps1 on | off | status
param([ValidateSet('on', 'off', 'status')][string]$State = 'status', [string]$Sandbox = 'agent-sandbox')
wsl -d $Sandbox -u root -e /usr/local/sbin/sandbox-ctl approvals $State
