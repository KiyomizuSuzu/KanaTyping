# Independently implemented Gradle distribution bootstrapper.
[CmdletBinding()]
param([Parameter(ValueFromRemainingArguments = $true)] [string[]] $GradleArgs)
$ErrorActionPreference = 'Stop'

# --------------------------------------------------
# Configuration
# --------------------------------------------------
$GradleVersion = '9.9.3'
$RequiredJavaVersion = 27
$ExpectedSha256 = '4f2135b741f272acc88c168a52202a0a63fceee0cd61ee753da79694cd2b1e4b'
$DistributionUrl = "https://services.gradle.org/distributions/gradle-$GradleVersion-bin.zip"
$AppHome = $PSScriptRoot
$BootstrapRoot = Join-Path $HOME ".gradle/lumy/distributions"
$GradleHome = Join-Path $BootstrapRoot "gradle-$GradleVersion"
$DistributionZip = Join-Path $BootstrapRoot "gradle-$GradleVersion-bin.zip"
$GradleExecutable = Join-Path $GradleHome 'bin/gradle.bat'

# --------------------------------------------------
# Environment validation
# --------------------------------------------------
if ($PSVersionTable.PSVersion.Major -lt 7) {
    throw 'PowerShell 7 or newer is required.'
}

# --------------------------------------------------
# Java discovery
# --------------------------------------------------
if ($env:JAVA_HOME) {
    $JavaHome = $env:JAVA_HOME
}
else {
    $JavaCommand = Get-Command java.exe -ErrorAction SilentlyContinue
    if (-not $JavaCommand) {
        throw "Java $RequiredJavaVersion is required. Set JAVA_HOME or add Java to PATH."
    }
    else {
        $JavaExe = $JavaCommand.Source
        $JavaHome = Split-Path -Parent (Split-Path -Parent $JavaExe)
    }
}

$JavaHome = [System.IO.Path]::GetFullPath($JavaHome)
$JavaExe = Join-Path $JavaHome 'bin/java.exe'

if (-not (Test-Path -LiteralPath $JavaExe -PathType Leaf)) {
    throw "Invalid Java installation: $JavaHome"
}

$JavaVersionOutput = & $JavaExe -XshowSettings:properties -version 2>&1 | Out-String

if ($LASTEXITCODE -ne 0) {
    throw "Unable to execute Java:`n$JavaVersionOutput"
}
elseif ($JavaVersionOutput -notmatch 'java\.specification\.version\s*=\s*27(?:\s|$)') {
    throw ("Incorrect Java version.`n" + "Required: Java $RequiredJavaVersion`n" + "Detected:`n$JavaVersionOutput`n" + "Set JAVA_HOME to a valid Java 27 installation.")
}

$env:JAVA_HOME = $JavaHome
$env:PATH = "$(Join-Path $JavaHome 'bin');$env:PATH"

Write-Host "JAVA_HOME: $env:JAVA_HOME" -ForegroundColor Green

# --------------------------------------------------
# Gradle distribution bootstrap
# --------------------------------------------------
New-Item -ItemType Directory -Force -Path $BootstrapRoot | Out-Null
if (-not (Test-Path -LiteralPath $GradleExecutable -PathType Leaf)) {
    $DownloadTemp = "$DistributionZip.download"
    try {
        Write-Host "Gradle $GradleVersion is not installed."
        Write-Host 'Downloading official Gradle distribution...'
        Invoke-WebRequest `
            -Uri $DistributionUrl `
            -OutFile $DownloadTemp
        Write-Host 'Verifying SHA-256 checksum...'
        $ActualSha256 = (Get-FileHash -LiteralPath $DownloadTemp -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($ActualSha256 -ne $ExpectedSha256) {
            throw "Checksum mismatch. Expected: $ExpectedSha256 Actual: $ActualSha256"
        }
        else {
            Write-Host 'Checksum verified.'
            Move-Item -LiteralPath $DownloadTemp -Destination $DistributionZip -Force
            Write-Host 'Extracting Gradle distribution...'
            Expand-Archive `
                -LiteralPath $DistributionZip `
                -DestinationPath $BootstrapRoot `
                -Force
        }
    }
    catch {
        Remove-Item -LiteralPath $DownloadTemp -Force -ErrorAction SilentlyContinue
        throw "Gradle bootstrap failed: $_"
    }
}
if (-not (Test-Path -LiteralPath $GradleExecutable -PathType Leaf)) {
    throw 'Gradle executable was not found after extraction.'
}

$env:GRADLE_HOME = $GradleHome
Write-Host "GRADLE_HOME: $GradleHome" -ForegroundColor Green

# --------------------------------------------------
# Execute Gradle
# --------------------------------------------------
Push-Location $AppHome
try {
    & $GradleExecutable @GradleArgs
    $ExitCode = $LASTEXITCODE
}
finally {
    Pop-Location
}
exit $ExitCode