# Installs Jyro CLI on Windows for the current user, or updates it:
#
#   irm https://www.jyro.dev/install.ps1 | iex
#
# $env:JYRO_VERSION      the version to install, such as 1.2.0. The newest by default.
# $env:JYRO_INSTALL_DIR  where the command goes. %LOCALAPPDATA%\Programs\jyro by default.
#
# Everything below the settings is the same in every RealTree tool's installer. It runs in Windows
# PowerShell 5.1 as well as PowerShell 7, and never calls exit, which would close the caller's window.

& {
    $ErrorActionPreference = 'Stop'
    # The progress bar makes a download several times slower in Windows PowerShell.
    $ProgressPreference = 'SilentlyContinue'

    $name = 'jyro'
    $title = 'Jyro CLI'
    $binary = 'Jyro.exe'   # the file inside the archive
    $releases = 'https://github.com/realtree-systems/jyro-cli/releases'
    $tagPrefix = 'v'
    $versionUrl = 'https://raw.githubusercontent.com/realtree-systems/jyro-cli/main/install/version.txt'
    $version = $env:JYRO_VERSION
    $installDir = $env:JYRO_INSTALL_DIR
    # A mirror holding version.txt and download/<tag>/<file>. The release workflow tests with one.
    $mirror = $env:JYRO_MIRROR

    if ($PSVersionTable.PSVersion.Major -ge 6 -and -not $IsWindows) {
        throw "This installer is for Windows. On Linux, use install.sh. On macOS: brew install realtree-systems/tap/$name"
    }
    if (-not [Environment]::Is64BitOperatingSystem) { throw "$title needs 64-bit Windows." }

    # Windows PowerShell offers only TLS 1.0 on older systems, which GitHub refuses.
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    if (-not $installDir) { $installDir = Join-Path $env:LOCALAPPDATA "Programs\$name" }
    if ($mirror) { $releases = $mirror; $versionUrl = "$mirror/version.txt" }

    if (-not $version) { $version = [string](Invoke-RestMethod -UseBasicParsing $versionUrl) }
    $version = $version.Trim() -replace '^v', ''
    if ($version -notmatch '^\d+\.\d+\.\d+(-[0-9A-Za-z.]+)?$') { throw "'$version' is not a version." }

    $file = "$name-win-x64.zip"   # Windows on Arm runs x64 programs.
    $from = "$releases/download/$tagPrefix$version"
    $work = Join-Path ([IO.Path]::GetTempPath()) "$name-install-$([Guid]::NewGuid().ToString('N'))"
    New-Item -ItemType Directory $work | Out-Null

    try {
        Write-Host "Downloading $title $version (win-x64)..."
        Invoke-WebRequest -UseBasicParsing "$from/$file" -OutFile "$work\$file"
        Invoke-WebRequest -UseBasicParsing "$from/SHA256SUMS.txt" -OutFile "$work\sums.txt"

        $expected = Get-Content "$work\sums.txt" |
            ForEach-Object { $hash, $of = $_ -split '\s+\*?', 2; if ($of -eq $file) { $hash } }
        if (-not $expected) { throw "SHA256SUMS.txt does not list $file." }
        if ((Get-FileHash "$work\$file" -Algorithm SHA256).Hash -ne $expected) {
            throw "$file does not match its checksum. Nothing was installed."
        }

        Expand-Archive "$work\$file" "$work\out"
        $new = Join-Path "$work\out" $binary
        if (-not (Test-Path $new)) { throw "$file does not hold $binary." }

        # Run before installing, so a build this system cannot run does not replace one it can.
        & $new --version | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "$title $version does not run on this system. Nothing was installed." }

        New-Item -ItemType Directory -Force $installDir | Out-Null
        $target = Join-Path $installDir "$name.exe"
        # Windows will not overwrite a running program, but will rename it.
        Remove-Item "$target.old*" -Force -ErrorAction SilentlyContinue
        if (Test-Path $target) { Move-Item $target "$target.old-$([Guid]::NewGuid().ToString('N'))" }
        Copy-Item $new $target
        Remove-Item "$target.old*" -Force -ErrorAction SilentlyContinue

        # Named for the tool, because the folder can be one the user shares between tools.
        foreach ($text in 'LICENSE.txt', 'THIRD-PARTY-NOTICES.txt') {
            if (Test-Path "$work\out\$text") { Copy-Item "$work\out\$text" "$installDir\$name-$text" -Force }
        }
    }
    finally {
        Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
    }

    Write-Host "Installed $title $version to $target"
    if (Test-Path "$installDir\$name-LICENSE.txt") { Write-Host "Its licence terms are in $installDir\$name-LICENSE.txt" }

    # Read and written through the registry, because [Environment]::SetEnvironmentVariable would
    # replace every %VARIABLE% in the user's PATH with its present value.
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
    try {
        $path = [string]$key.GetValue('Path', '', 'DoNotExpandEnvironmentNames')
        if (($path -split ';') -notcontains $installDir) {
            $key.SetValue('Path', (@($path.TrimEnd(';'), $installDir) | Where-Object { $_ }) -join ';', 'ExpandString')
            # Setting any variable through .NET tells running programs that the environment changed.
            [Environment]::SetEnvironmentVariable("$name-installer", $null, 'User')
            Write-Host "Added $installDir to your PATH. Terminals already open need restarting to see it."
        }
    }
    finally { $key.Dispose() }

    if (($env:Path -split ';') -notcontains $installDir) { $env:Path = "$env:Path;$installDir" }
}
