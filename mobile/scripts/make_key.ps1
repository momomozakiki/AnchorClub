# Makes the club's own signing key, once, on the owner's PC. Android installs an update only when it is signed with the same key as the
# app that is there, so this one key signs every version from now on. Nothing here goes into the repository.
#   Run it in PowerShell from the mobile folder:   .\scripts\make_key.ps1
# Then copy the whole folder to a second safe place, such as a USB stick that stays at home. Without the key no update can be made.
[CmdletBinding()]
param(
    [string]$ToolsRoot = "$env:USERPROFILE\develop\anchorclub-android",
    [string]$KeyFolder = "$env:USERPROFILE\develop\anchorclub-key"
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$keytool = Join-Path $ToolsRoot 'jdk-17\bin\keytool.exe'
if (-not (Test-Path -LiteralPath $keytool)) { throw "Java is missing: $keytool. Set up the tools first (mobile\README.md)." }
$store = Join-Path $KeyFolder 'anchorclub.jks'
$properties = Join-Path $KeyFolder 'key.properties'
if ((Test-Path -LiteralPath $store) -or (Test-Path -LiteralPath $properties)) { throw "There is a key already in $KeyFolder. It is never replaced: phones would refuse the next update." }

New-Item -ItemType Directory -Path $KeyFolder -Force | Out-Null
# Only this Windows user can open the folder.
& icacls $KeyFolder /inheritance:r /grant:r "${env:USERNAME}:(OI)(CI)F" | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Could not close the folder to other users.' }

# 32 letters and digits, made here and never shown. It goes to keytool in its environment, so that it isn't in the list of running programs.
$bytes = New-Object byte[] 64
$random = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$letters = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789'
$password = ''
while ($password.Length -lt 32) {
    $random.GetBytes($bytes)
    foreach ($b in $bytes) { if ($b -lt 228 -and $password.Length -lt 32) { $password += $letters[$b % 57] } }
}
$env:ANCHORCLUB_KEY_PASSWORD = $password
try {
    & $keytool -genkeypair -keystore $store -storetype PKCS12 -alias anchorclub -keyalg RSA -keysize 4096 -validity 12000 `
        -dname 'CN=AnchorClub' '-storepass:env' ANCHORCLUB_KEY_PASSWORD
    if ($LASTEXITCODE -ne 0) { throw "keytool failed with exit code $LASTEXITCODE." }
}
finally { Remove-Item Env:\ANCHORCLUB_KEY_PASSWORD }
[System.IO.File]::WriteAllText($properties, "storeFile=anchorclub.jks`nstorePassword=$password`nkeyAlias=anchorclub`n", [System.Text.Encoding]::ASCII)

Write-Host "The key is in $KeyFolder. scripts\build_apk.ps1 uses it from now on."
Write-Warning "Copy the whole folder $KeyFolder to a second safe place now. If it is lost, no phone can take an update any more."
