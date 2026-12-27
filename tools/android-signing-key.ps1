<#
.SYNOPSIS
Creates readr's Android signing key and stores it as GitHub Actions secrets.

.DESCRIPTION
Android installs an update only when it is signed with the same key as the installed app. CI signs
the release APK with the key in the ANDROID_KEYSTORE_* secrets (.github/workflows/build.yml); without
them it falls back to a key that lives only in the Actions cache.

This script runs once:
  1. creates the key (RSA 4096, PKCS12, alias "readr", valid for about 27 years) with a random password;
  2. sets the four secrets with gh;
  3. starts a build, so the next release is signed with it (-NoBuild skips this).

The key file and its password stay in -OutDir, outside the repository. Back both up (a password
manager is a good place): CI only needs the secrets, but the key cannot be read back from GitHub.
The password is never printed.

Needs gh (signed in) and openssl (Git for Windows ships one).

.EXAMPLE
powershell -ExecutionPolicy Bypass -File tools\android-signing-key.ps1
#>
param(
  [string]$Repo = 'johnnyjack123/readr',
  [string]$OutDir = (Join-Path $env:USERPROFILE 'readr-signing'),
  # Replace secrets that are already set. Phones with an APK signed by the old key must uninstall once.
  [switch]$Replace,
  [switch]$NoBuild
)
$ErrorActionPreference = 'Stop'

$openssl = @(
  (Get-Command openssl -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty Source),
  "$env:ProgramFiles\Git\mingw64\bin\openssl.exe",
  "$env:ProgramFiles\Git\usr\bin\openssl.exe"
) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if (-not $openssl) { throw 'openssl not found. Install Git for Windows, which ships one.' }
if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { throw 'gh not found: https://cli.github.com' }

$existing = @(gh secret list -R $Repo --json name --jq '.[].name')
if ($LASTEXITCODE -ne 0) { throw "Cannot list the secrets of $Repo. Sign in with: gh auth login" }
if ($existing -contains 'ANDROID_KEYSTORE_BASE64' -and -not $Replace) {
  throw "$Repo already has a signing key. A new one means every phone must uninstall readr once; pass -Replace if that is what you want."
}

$keystore = Join-Path $OutDir 'readr-release.p12'
$passwordFile = Join-Path $OutDir 'password.txt'
if ((Test-Path $keystore) -or (Test-Path $passwordFile)) {
  throw "$OutDir already holds a key. Move it away first; it may be the one your installed app is signed with."
}
New-Item -ItemType Directory -Force $OutDir | Out-Null

# 24 random bytes, base64url: 32 characters that need no quoting anywhere.
$bytes = New-Object byte[] 24
[Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
$password = [Convert]::ToBase64String($bytes).Replace('+', '-').Replace('/', '_')

Write-Host 'Creating the key ...'
# openssl reads the password from the environment, so it never appears on a command line. The
# private key is written encrypted with it and deleted once it is in the keystore.
$env:READR_KS_PASS = $password
$work = Join-Path $OutDir 'work'
New-Item -ItemType Directory -Force $work | Out-Null
try {
  & $openssl req -x509 -newkey rsa:4096 -sha256 -days 10000 -subj '/CN=readr' -quiet `
    -keyout "$work\key.pem" -passout env:READR_KS_PASS -out "$work\cert.pem"
  if ($LASTEXITCODE -ne 0) { throw 'openssl could not create the key.' }
  # PKCS12 with the friendly name "readr", which Java reads as the key alias.
  & $openssl pkcs12 -export -name readr -inkey "$work\key.pem" -passin env:READR_KS_PASS `
    -in "$work\cert.pem" -passout env:READR_KS_PASS -out $keystore
  if ($LASTEXITCODE -ne 0) { throw 'openssl could not write the keystore.' }
  $fingerprint = (& $openssl x509 -in "$work\cert.pem" -noout -fingerprint -sha256) -replace '^.*=', '' -replace ':', ''
} finally {
  Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
  Remove-Item Env:\READR_KS_PASS -ErrorAction SilentlyContinue
}
Set-Content -Path $passwordFile -Value $password -NoNewline -Encoding ascii

Write-Host 'Setting the secrets ...'
function Set-RepoSecret([string]$Name, [string]$Value) {
  gh secret set $Name -R $Repo --body $Value
  if ($LASTEXITCODE -ne 0) { throw "Could not set $Name." }
}
# The keystore goes last: CI uses the secrets only once it is there.
Set-RepoSecret ANDROID_KEYSTORE_PASSWORD $password
Set-RepoSecret ANDROID_KEY_PASSWORD $password
Set-RepoSecret ANDROID_KEY_ALIAS 'readr'
Set-RepoSecret ANDROID_KEYSTORE_BASE64 ([Convert]::ToBase64String([IO.File]::ReadAllBytes($keystore)))

if (-not $NoBuild) {
  Write-Host 'Starting a build ...'
  gh workflow run build.yml -R $Repo --ref main
  if ($LASTEXITCODE -ne 0) { Write-Warning "Could not start a build; the next push to main uses the new key." }
}

Write-Host ''
Write-Host 'Done.' -ForegroundColor Green
Write-Host "Certificate SHA-256: $($fingerprint.ToLower())"
Write-Host '  The next release shows the same value under "Signing certificate" in the Android job.'
Write-Host "Key and password: $OutDir"
Write-Host '  Back up both files (for example in your password manager), then you may delete the folder.'
Write-Host 'On the phone: uninstall readr once, then install the new release. Later updates install over it.'
