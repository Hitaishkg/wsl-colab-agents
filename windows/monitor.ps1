# Live monitor for the agent sandbox. Shows what the agent does from the outside; never shows chat content.
# Run in its own window:  .\windows\monitor.ps1
# Ctrl+C to close it. Kill switch, if anything looks wrong:  windows\kill.ps1
param([int]$Every = 5, [int]$Rows = 15, [string]$Name = 'agent-sandbox', [string]$OpsDistro = 'Ubuntu',
      [string]$Vhd = "$env:USERPROFILE\WSL\agent-sandbox\ext4.vhdx")
# Model request logs from the Colab module (if installed) in your ops distro
$opsUser = (wsl -d $OpsDistro -- whoami 2>$null | Select-Object -First 1)
$modelLogs = if ($opsUser) { "\\wsl.localhost\$OpsDistro\home\$($opsUser.Trim())\agent-ops\logs" } else { '' }
$vhd = $Vhd

while ($true) {
    $running = (wsl --list --running --quiet) -replace "`0", '' | Where-Object { $_.Trim() -eq $Name }
    $out = @()
    $out += ('AGENT MONITOR  {0}   sandbox: {1}   disk: {2:N1} GB   (Ctrl+C to close, kill switch: windows\kill.ps1)' -f `
        (Get-Date -Format 'HH:mm:ss'), $(if ($running) { 'RUNNING' } else { 'stopped' }), ((Get-Item $vhd -ErrorAction SilentlyContinue).Length / 1GB))
    if ($running) {
        $strict = (wsl -d $Name -u root -e /usr/local/sbin/sandbox-ctl strict status 2>$null) -join ' '
        $out += "network: $strict   (switch: .\windows\agent-strict.ps1 on|off)"
        $rootm = ((wsl -d $Name -u root -- cat /etc/agent-sandbox/root-mode 2>$null) -join '').Trim()
        if (-not $rootm) { $rootm = 'off' }
        $out += "root access: $rootm   (switch: .\windows\agent-root.ps1 apt|full on|off)"
    }
    $out += '', '-- Agent processes (top by CPU: pid, running for, %cpu, memory KB, command) --'
    if ($running) {
        # Asking only while it runs, so the monitor never starts the sandbox by itself.
        $out += wsl -d $Name -u root -- ps -u agent -o pid=,etime=,pcpu=,rss=,args= --sort=-pcpu 2>$null |
            Select-Object -First 8 | ForEach-Object { $_.Substring(0, [Math]::Min(150, $_.Length)) }
        $out += '', "-- Internet: last $Rows connections (site, sent, received) --"
        $out += wsl -d $Name -u root -- /usr/local/sbin/egress-summary $Rows 2>$null
    } else { $out += '(sandbox not running)' }
    $out += '', '-- Model requests (counts and timings only, no content) --'
    $f = Join-Path $modelLogs ('requests-{0}.jsonl' -f (Get-Date -Format 'yyyy-MM-dd'))
    if ($modelLogs -and (Test-Path $f)) {
        $req = Get-Content $f -Tail 200 | ForEach-Object { try { $_ | ConvertFrom-Json } catch {} } | Where-Object { $_.method -eq 'POST' }
        $last = $req | Select-Object -Last 1
        $out += ('Today (last 200 lines): {0} requests   last at {1}, status {2}, {3} ms' -f @($req).Count, $last.ts, $last.status, $last.ms)
    } else { $out += '(no model requests today)' }
    Clear-Host
    foreach ($line in $out) { if ($line -match '<--|blocked or failed: [1-9]') { Write-Host $line -ForegroundColor Yellow } elseif ($line -like '--*') { Write-Host $line -ForegroundColor Cyan } else { Write-Host $line } }
    Start-Sleep -Seconds $Every
}
