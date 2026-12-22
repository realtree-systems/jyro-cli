# Runs install.ps1 against a built archive, served as GitHub serves it.
#
#   ci/test-install.ps1 -Version <version> -Dist <directory of archives>
param([string]$Version, [string]$Dist)
$ErrorActionPreference = 'Stop'

$script = Get-Content "$PSScriptRoot\..\install\install.ps1" -Raw
$work = Join-Path $env:RUNNER_TEMP "install-$([Guid]::NewGuid().ToString('N'))"
$good = "$work\mirror\download\v$Version"
$bad = "$work\mirror\download\v0.0.1"
New-Item -ItemType Directory $good, $bad | Out-Null
Copy-Item "$Dist\jyro-win-x64.zip" $good
$hash = (Get-FileHash "$good\jyro-win-x64.zip" -Algorithm SHA256).Hash.ToLower()
Set-Content "$good\SHA256SUMS.txt" "$hash  jyro-win-x64.zip"
Set-Content "$work\mirror\version.txt" $Version
Copy-Item "$good\*" $bad
Add-Content "$bad\jyro-win-x64.zip" 'changed'

$server = Start-Process python -ArgumentList '-m', 'http.server', '8765', '--bind', '127.0.0.1', '--directory', "$work\mirror" -PassThru -WindowStyle Hidden
$environment = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
$before = [string]$environment.GetValue('Path', '', 'DoNotExpandEnvironmentNames')
$holder = $null
try {
    for ($i = 0; $i -lt 30; $i++) {
        try { Invoke-WebRequest -UseBasicParsing http://127.0.0.1:8765/version.txt | Out-Null; break } catch { Start-Sleep 1 }
    }

    $env:JYRO_MIRROR = 'http://127.0.0.1:8765'
    $env:JYRO_INSTALL_DIR = "$work\bin"
    $environment.SetValue('Path', '%USERPROFILE%\kept', 'ExpandString')

    function Assert-Installed {
        # A build in a checkout adds +<commit> to the version.
        $said = ((& "$work\bin\jyro.exe" --version) -split '\+')[0]
        if ($said -ne "jyro $Version") { throw "Expected jyro $Version, and it said '$said'." }
        foreach ($text in 'LICENSE.txt', 'THIRD-PARTY-NOTICES.txt') {
            if (-not (Test-Path "$work\bin\jyro-$text")) { throw "jyro-$text was not installed." }
        }
    }

    Invoke-Expression $script
    Assert-Installed

    # Again, with the program held open as Windows holds a running one: it may be renamed or
    # deleted, and not written to.
    $holder = [IO.File]::Open("$work\bin\jyro.exe", 'Open', 'Read', 'Read, Delete')
    Invoke-Expression $script
    Assert-Installed
    $holder.Dispose()

    $path = $environment.GetValue('Path', '', 'DoNotExpandEnvironmentNames')
    if ($path -ne "%USERPROFILE%\kept;$work\bin") { throw "PATH came out as '$path'." }

    $env:JYRO_VERSION = '0.0.1'
    $refused = $false
    try { Invoke-Expression $script } catch { $refused = "$_" -match 'checksum' }
    if (-not $refused) { throw 'A changed archive was not refused for its checksum.' }
    Assert-Installed
    Write-Host 'install.ps1 works.'
}
finally {
    if ($holder) { $holder.Dispose() }
    Remove-Item Env:JYRO_MIRROR, Env:JYRO_INSTALL_DIR, Env:JYRO_VERSION -ErrorAction SilentlyContinue
    $environment.SetValue('Path', $before, 'ExpandString')
    $environment.Dispose()
    Stop-Process $server -ErrorAction SilentlyContinue
}
