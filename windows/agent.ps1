# Opens the agent's shell (user "agent", no root, inside its private network). Same as picking the distro in Windows Terminal.
# Run:  .\windows\agent.ps1 [-Name agent-sandbox]     then type: hermes   (or opencode)
param([string]$Name = 'agent-sandbox')
wsl -d $Name -u root -- /usr/local/sbin/agent-enter
