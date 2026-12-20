# Owner's controls for the sandbox, from Windows. Same commands as sandbox-ctl inside it.
#   .\windows\sandbox.ps1 status
#   .\windows\sandbox.ps1 net allowlist          (open | allowlist | offline)
#   .\windows\sandbox.ps1 allow pypi.org
#   .\windows\sandbox.ps1 share C:\Users\me\data data ro
#   .\windows\sandbox.ps1 port in 11434          (agent may reach Ollama on 127.0.0.1:11434)
#   .\windows\sandbox.ps1 port out 3000          (agent's dev server shows on Windows at localhost:3000)
#   .\windows\sandbox.ps1 limits 6G 4
#   .\windows\sandbox.ps1 secret set openai https://api.openai.com Authorization "Bearer "   (asks for the key; it is never shown)
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Args2)
$Name = if ($env:AGENT_SANDBOX) { $env:AGENT_SANDBOX } else { 'agent-sandbox' }
if (-not $Args2) { $Args2 = @('status') }
if ($Args2[0] -eq 'secret' -and $Args2[1] -eq 'set') {
    $s = Read-Host -AsSecureString "Key for '$($Args2[2])' (typed text is hidden)"
    $plain = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s))
    $plain | wsl -d $Name -u root -- /usr/local/sbin/sandbox-ctl @Args2
    Remove-Variable plain
} else {
    wsl -d $Name -u root -- /usr/local/sbin/sandbox-ctl @Args2
}
