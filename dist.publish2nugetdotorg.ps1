#requires -Version 7.0
<#
.SYNOPSIS
    Signs the font packages of the current pins and pushes them to nuget.org.

.DESCRIPTION
    Nothing is built here. For the version that each project file in src/ names, the script
      1. downloads the .nupkg from its GitHub release (<Family>-v<Version>),
      2. checks that every dependency is on nuget.org,
      3. author-signs copies of them with the code signing certificate in CurrentUser\My,
      4. checks that signing added the signature and changed nothing else,
      5. with -Push, pushes them to nuget.org.

    Without -Push it stops after step 4. A nuget.org version cannot be replaced or deleted, only unlisted.
    Running it again is safe: packages already signed from the same bits are reused, and packages already
    on nuget.org are skipped.

    Downloading needs the GitHub CLI, signed in (gh auth login).
    Pushing uses NUGET_API_KEY, else the key stored with nuget setapikey, else asks for one. The first push of a new
    package id needs a key that may push new packages.
    Kept in step with dist.publish2nugetdotorg.ps1 of lextudio/openavalon.

.EXAMPLE
    ./dist.publish2nugetdotorg.ps1
    Downloads, checks and signs.

.EXAMPLE
    ./dist.publish2nugetdotorg.ps1 -Push
    Does the same, then pushes to nuget.org.
#>
[CmdletBinding()]
param(
    # Common name of the signing certificate; needed only when CurrentUser\My holds more than one valid one.
    [string]$CertificateSubject,
    # Download and check only; needs no certificate.
    [switch]$SkipSign,
    [switch]$Push
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$ProgressPreference = 'SilentlyContinue'

if ($SkipSign -and $Push) { throw '-SkipSign and -Push exclude each other: only signed packages are pushed.' }

$packages = @(foreach ($project in Get-ChildItem (Join-Path $PSScriptRoot 'src') -Recurse -Filter *.csproj) {
    $properties = ([xml](Get-Content -LiteralPath $project.FullName -Raw)).Project.PropertyGroup
    [pscustomobject]@{ Tag = "$($project.BaseName)-v$($properties.Version)"; File = "$($properties.PackageId).$($properties.Version).nupkg" }
})
if (-not $packages) { throw 'No project in src/.' }
$files = @($packages.File)
$timestamper = 'http://timestamp.digicert.com'
$nugetOrg = 'https://api.nuget.org/v3/index.json'
$root = Join-Path $PSScriptRoot 'artifacts/nugetdotorg'
$unsignedDir = Join-Path $root 'unsigned'
$signedDir = Join-Path $root 'signed'

function Read-Manifest([string]$Path) {
    $archive = [IO.Compression.ZipFile]::OpenRead($Path)
    try {
        $entry = $archive.Entries | Where-Object { $_.FullName -like '*.nuspec' -and $_.FullName -notlike '*/*' } | Select-Object -First 1
        if (-not $entry) { throw "$Path has no nuspec." }
        $reader = [IO.StreamReader]::new($entry.Open())
        try { return ([xml]$reader.ReadToEnd()).package.metadata } finally { $reader.Dispose() }
    } finally { $archive.Dispose() }
}

# Name and SHA-256 of every file in the package except the signature.
function Get-ContentList([string]$Path) {
    $archive = [IO.Compression.ZipFile]::OpenRead($Path)
    try {
        $archive.Entries | Where-Object FullName -ne '.signature.p7s' | ForEach-Object {
            $stream = $_.Open()
            try { "$($_.FullName) $([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($stream)))" }
            finally { $stream.Dispose() }
        } | Sort-Object -CaseSensitive
    } finally { $archive.Dispose() }
}

function Test-SameContent([string]$Left, [string]$Right) {
    ((Get-ContentList $Left) -join "`n") -ceq ((Get-ContentList $Right) -join "`n")
}

# Verifies the signature and that it was made with the given certificate.
function Test-Signature([string]$Path, [string]$Fingerprint) {
    $script:verifyOutput = & dotnet nuget verify --all $Path --certificate-fingerprint $Fingerprint 2>&1 | Out-String
    return $LASTEXITCODE -eq 0
}

function Test-OnNuGetOrg([string]$Id, [string]$PackageVersion) {
    $uri = "https://api.nuget.org/v3-flatcontainer/$($Id.ToLowerInvariant())/$($PackageVersion.ToLowerInvariant())/$($Id.ToLowerInvariant()).nuspec"
    $response = Invoke-WebRequest $uri -Method Head -SkipHttpErrorCheck -MaximumRetryCount 3 -RetryIntervalSec 2
    if ($response.StatusCode -notin 200, 404) { throw "nuget.org answered $($response.StatusCode) for $uri." }
    return $response.StatusCode -eq 200
}

# --- 1. Download --------------------------------------------------------------------------------------------------
if (Test-Path -LiteralPath $unsignedDir) { Remove-Item -LiteralPath $unsignedDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $unsignedDir, $signedDir | Out-Null
$dependencies = @()
foreach ($package in $packages) {
    $file = $package.File
    gh release download $package.Tag --repo lextudio/fonts --pattern $file --dir $unsignedDir
    if ($LASTEXITCODE -ne 0) { throw "Could not download $file from the release $($package.Tag). Is the publish run done, and the GitHub CLI signed in (gh auth login)?" }
    $path = Join-Path $unsignedDir $file
    $manifest = Read-Manifest $path
    if ("$($manifest.id).$($manifest.version)" -ne [IO.Path]::GetFileNameWithoutExtension($file)) { throw "$path contains $($manifest.id) $($manifest.version)." }
    $dependencies += $manifest.SelectNodes("//*[local-name()='dependency']") |
        ForEach-Object { [pscustomobject]@{ Id = $_.id; Version = $_.version.Trim('[', ']', '(', ')').Split(',')[0].Trim() } }
    Write-Host ("  {0} ({1:n1} MB)" -f $file, ((Get-Item -LiteralPath $path).Length / 1MB))
}

# --- 2. Dependencies ----------------------------------------------------------------------------------------------
# OpenAvalon.Runtime reaches GitHub Packages first. Until it is on nuget.org too, nobody could restore these packages there.
$missing = foreach ($dependency in $dependencies | Sort-Object Id, Version -Unique) {
    if (-not (Test-OnNuGetOrg $dependency.Id $dependency.Version)) { "$($dependency.Id) $($dependency.Version)" }
}
if ($missing) { throw "Dependencies missing from nuget.org, publish them first: $($missing -join '; ')." }
Write-Host 'Every dependency is on nuget.org.'

if ($SkipSign) { Write-Host "Unsigned packages: $unsignedDir"; return }

# --- 3. Sign ------------------------------------------------------------------------------------------------------
$now = Get-Date
$certificates = @(Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert |
    Where-Object { $_.HasPrivateKey -and $_.NotBefore -le $now -and $_.NotAfter -gt $now -and
        (-not $CertificateSubject -or $_.GetNameInfo('SimpleName', $false) -eq $CertificateSubject) })
if (-not $certificates) { throw 'No matching valid code signing certificate in CurrentUser\My. Is the token plugged in?' }
# A renewed certificate sits beside the old one under the same name: take the one that lasts longest.
if (@($certificates | ForEach-Object { $_.GetNameInfo('SimpleName', $false) } | Sort-Object -Unique).Count -gt 1) {
    throw 'CurrentUser\My has code signing certificates with different names: choose one with -CertificateSubject.'
}
$certificate = $certificates | Sort-Object NotAfter -Descending | Select-Object -First 1
$fingerprint = $certificate.GetCertHashString([Security.Cryptography.HashAlgorithmName]::SHA256)
Write-Host "Signing with $($certificate.Subject), valid until $($certificate.NotAfter.ToString('yyyy-MM-dd'))."

$toSign = @(foreach ($file in $files) {
    $signed = Join-Path $signedDir $file
    if ((Test-Path -LiteralPath $signed) -and (Test-Signature $signed $fingerprint) -and
        (Test-SameContent (Join-Path $unsignedDir $file) $signed)) {
        Write-Host "  $file is already signed."
    } else {
        Remove-Item -LiteralPath $signed -Force -ErrorAction Ignore
        $file
    }
})
if ($toSign) {
    # One process signs them all: a hardware token asks for its PIN per process, not per package.
    $paths = @($toSign | ForEach-Object { Join-Path $unsignedDir $_ })
    & dotnet nuget sign @paths --output $signedDir --certificate-fingerprint $fingerprint --timestamper $timestamper | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'Signing failed. Run the same command again to continue: packages already signed are reused.' }
}
foreach ($file in $toSign) {
    $signed = Join-Path $signedDir $file
    if (-not (Test-Signature $signed $fingerprint)) { throw "The signature of $signed does not verify:`n$verifyOutput" }
    if (-not (Test-SameContent (Join-Path $unsignedDir $file) $signed)) { throw "Signing changed the contents of $file." }
    Write-Host "  $file signed and verified."
}
Write-Host "Signed packages: $signedDir"

# --- 4. Push ------------------------------------------------------------------------------------------------------
if (-not $Push) {
    Write-Host 'Nothing was pushed. Run again with -Push to publish these packages to nuget.org.'
    return
}

# dotnet finds the key itself, in NUGET_API_KEY or in the user's NuGet.Config (nuget setapikey stores it there,
# encrypted), so it never appears on the command line. Only the presence of a stored key is checked here.
$userConfig = Join-Path $env:APPDATA 'NuGet/NuGet.Config'
$hasStoredKey = (Test-Path -LiteralPath $userConfig) -and
    $null -ne ([xml](Get-Content -LiteralPath $userConfig -Raw)).SelectSingleNode("/configuration/apikeys/add[@key='https://www.nuget.org']")
$askedForKey = [string]::IsNullOrWhiteSpace($env:NUGET_API_KEY) -and -not $hasStoredKey
try {
    if ($askedForKey) {
        $env:NUGET_API_KEY = Read-Host 'nuget.org API key' -MaskInput
        if ([string]::IsNullOrWhiteSpace($env:NUGET_API_KEY)) { throw 'No nuget.org API key.' }
    }
    foreach ($file in $files) {
        Write-Host "Pushing $file"
        # Not --skip-duplicate: it takes every 409 for a package that is already there, also a refused reserved ID.
        & dotnet nuget push (Join-Path $signedDir $file) --source $nugetOrg --timeout 1800 2>&1 | Tee-Object -Variable output | Out-Host
        if ($LASTEXITCODE -ne 0) {
            if ("$output" -notmatch '\b409\b' -or "$output" -match 'reserved') {
                throw "Pushing $file failed. Run the same command again to continue: packages already pushed are skipped."
            }
            Write-Host "Skipped ${file}: nuget.org already has it."
        }
    }
} finally {
    if ($askedForKey) { Remove-Item Env:NUGET_API_KEY -ErrorAction Ignore }
}
Write-Host "Pushed $($files.Count) packages. nuget.org validates them before they are listed."
