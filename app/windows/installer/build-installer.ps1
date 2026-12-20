# Compiles readr.iss into readr-<version>-windows-<arch>-setup.exe.
# Used by CI; installs Inno Setup first when the runner does not have it.
param(
  [Parameter(Mandatory)] [ValidateSet('x64', 'arm64')] [string] $Arch,
  [Parameter(Mandatory)] [string] $Version,
  [Parameter(Mandatory)] [string] $BuildDir,
  [Parameter(Mandatory)] [string] $OutDir
)
$ErrorActionPreference = 'Stop'

function Find-Iscc {
  $roots = @(${env:ProgramFiles(x86)}, $env:ProgramFiles) | Where-Object { $_ }
  foreach ($root in $roots) {
    $hit = Get-ChildItem -Path $root -Filter 'Inno Setup*' -Directory -ErrorAction SilentlyContinue |
      ForEach-Object { Join-Path $_.FullName 'ISCC.exe' } |
      Where-Object { Test-Path $_ } |
      Select-Object -First 1
    if ($hit) { return $hit }
  }
  return $null
}

$iscc = Find-Iscc
if (-not $iscc) {
  if (Get-Command choco -ErrorAction SilentlyContinue) {
    choco install innosetup -y --no-progress | Out-Null
  } else {
    $setup = Join-Path $env:RUNNER_TEMP 'innosetup.exe'
    Invoke-WebRequest -Uri 'https://jrsoftware.org/download.php/is.exe' -OutFile $setup
    Start-Process -FilePath $setup -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/SP-' -Wait
  }
  $iscc = Find-Iscc
}
if (-not $iscc) { throw 'Inno Setup compiler (ISCC.exe) not found' }

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
& $iscc /Q "/DAppVersion=$Version" "/DArch=$Arch" "/DBuildDir=$((Resolve-Path $BuildDir).Path)" "/O$((Resolve-Path $OutDir).Path)" (Join-Path $PSScriptRoot 'readr.iss')
if ($LASTEXITCODE -ne 0) { throw "ISCC failed with exit code $LASTEXITCODE" }
Get-ChildItem $OutDir -Filter '*.exe' | ForEach-Object { '{0} ({1:N1} MB)' -f $_.Name, ($_.Length / 1MB) }
