# Builds, inspects and stages the AnchorClub Android APK. With -Bundle: the .aab file for Google Play instead (docs/google-play).
# Java, the Android SDK and the caches are private to this project, because other projects
# on the same PC pin other versions; nothing machine-wide is changed.
[CmdletBinding()]
param(
    [string]$ToolsRoot = "$env:USERPROFILE\develop\anchorclub-android",
    [string]$KeyFolder = "$env:USERPROFILE\develop\anchorclub-key",
    [switch]$Bundle
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-PubspecVersion([string]$Text) {
    # Anchored at line start so an indented "version:" under a dependency is never picked up.
    $match = [regex]::Match($Text, '(?m)^version:\s*(\S+)')
    if (-not $match.Success) { throw 'pubspec.yaml has no "version:" line.' }
    $version = $match.Groups[1].Value
    if ($version -notmatch '^\d+\.\d+\.\d+\+\d+$') {
        throw "pubspec.yaml version '$version' is not in the form 1.2.3+4."
    }
    return $version
}

function Get-FvmFlutterVersion([string]$Text) {
    $config = $Text | ConvertFrom-Json
    if (-not $config.PSObject.Properties['flutter']) { throw '.fvmrc has no "flutter" key.' }
    $version = [string]$config.flutter
    # The value becomes part of a path that gets executed, so only a plain version is accepted.
    if ($version -notmatch '^\d+\.\d+\.\d+[0-9A-Za-z.\-]*$') { throw ".fvmrc flutter value '$version' is not a version number." }
    return $version
}

function Get-SupabaseSettings([string[]]$Lines) {
    $values = @{}
    foreach ($line in $Lines) {
        if ($line -match '^\s*#') { continue }
        if ($line -match '^\s*(?:export\s+)?([A-Za-z_]\w*)\s*=\s*(.*?)\s*$') {
            $name = $Matches[1]
            $value = $Matches[2]
            if ($value -match '^"(.*)"$' -or $value -match "^'(.*)'$") { $value = $Matches[1] }
            $values[$name] = $value
        }
    }
    $url = [string]$values['VITE_SUPABASE_URL']
    $key = [string]$values['VITE_SUPABASE_ANON_KEY']
    # Only a bare https address: flutter.bat runs under cmd, which would act on characters such as "&".
    if ($url -notmatch '^https://[A-Za-z0-9.\-]+(:\d+)?/?$') {
        throw '.env.production: VITE_SUPABASE_URL must be an https address such as https://name.supabase.co'
    }
    # A secret or service_role key inside an APK can be read by anyone, so only publishable keys pass.
    # The value is left out of the message on purpose.
    if ($key -cnotmatch '^sb_publishable_[A-Za-z0-9_\-]+$') {
        throw '.env.production: VITE_SUPABASE_ANON_KEY must be a publishable key (starting sb_publishable_).'
    }
    return @{ Url = $url; Key = $key }
}

function Assert-VersionNotBuilt([string]$VersionedApk) {
    if (Test-Path -LiteralPath $VersionedApk) {
        throw ("$VersionedApk already exists. Two different builds must not share a version: " +
            'raise "version" in mobile\pubspec.yaml and add a mobile\CHANGELOG.md entry.')
    }
}

function Find-TextInApk([string]$ApkPath, [string[]]$Needles) {
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    # ISO-8859-1 maps every byte to one character, so an ordinal string search is a fast byte search.
    $latin1 = [System.Text.Encoding]::GetEncoding(28591)
    $zip = [System.IO.Compression.ZipFile]::OpenRead($ApkPath)
    try {
        foreach ($entry in $zip.Entries) {
            if ($entry.FullName -cnotmatch '^(?:base/)?lib/([^/]+)/libapp\.so$') { continue }    # in a bundle it is under "base"
            $abi = $Matches[1]
            $buffer = New-Object System.IO.MemoryStream
            $stream = $entry.Open()
            try { $stream.CopyTo($buffer) } finally { $stream.Dispose() }
            $text = $latin1.GetString($buffer.ToArray())
            $buffer.Dispose()
            $found = @(foreach ($needle in $Needles) { $text.IndexOf($needle, [System.StringComparison]::Ordinal) -ge 0 })
            New-Object PSObject -Property @{ Abi = $abi; Found = $found }
        }
    }
    finally { $zip.Dispose() }
}

function Get-BundleManifest([string]$BundlePath) {
    # A bundle's manifest isn't plain text, but its words are in it as they are.
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [System.IO.Compression.ZipFile]::OpenRead($BundlePath)
    try {
        $entry = $zip.GetEntry('base/manifest/AndroidManifest.xml')
        if ($null -eq $entry) { throw 'No base/manifest/AndroidManifest.xml in the bundle.' }
        $buffer = New-Object System.IO.MemoryStream
        $stream = $entry.Open()
        try { $stream.CopyTo($buffer) } finally { $stream.Dispose() }
        return [System.Text.Encoding]::GetEncoding(28591).GetString($buffer.ToArray())
    }
    finally { $zip.Dispose() }
}

function Invoke-Native([string]$What, [scriptblock]$Command) {
    # Windows PowerShell 5.1 turns a program's stderr into error records when the host is redirected;
    # under 'Stop' a mere warning would then abort the build. The exit code decides instead.
    $ErrorActionPreference = 'Continue'
    & $Command
    if ($LASTEXITCODE -ne 0) { throw "$What failed with exit code $LASTEXITCODE." }
}

function Write-Sha256File([string]$Path, [string]$Hash) {
    $name = Split-Path -Leaf $Path
    # Set-Content would end the line with CRLF, and sha256sum then looks for a file name ending in CR.
    [System.IO.File]::WriteAllText("$Path.sha256", "$Hash  $name`n", [System.Text.Encoding]::ASCII)
}

$mobile = Split-Path -Parent $PSScriptRoot
$repo = Split-Path -Parent $mobile
$tools = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ToolsRoot)

$jdk = Join-Path $tools 'jdk-17'
$sdk = Join-Path $tools 'sdk'
$buildTools = Join-Path $sdk 'build-tools\36.0.0'
$aapt2 = Join-Path $buildTools 'aapt2.exe'
$apksigner = Join-Path $buildTools 'apksigner.bat'
$keytool = Join-Path $jdk 'bin\keytool.exe'
$envFile = Join-Path $repo '.env.production'

$flutterVersion = Get-FvmFlutterVersion (Get-Content -LiteralPath (Join-Path $mobile '.fvmrc') -Raw)
$flutterHome = Join-Path $env:USERPROFILE "fvm\versions\$flutterVersion"
# Full path only: a bare "flutter" or "fvm" could pick up the shared install that other projects use.
$flutter = Join-Path $flutterHome 'bin\flutter.bat'
$flutterInfo = Join-Path $flutterHome 'bin\cache\flutter.version.json'

$required = @(
    @{ Path = (Join-Path $jdk 'bin\java.exe'); What = 'Java 17 (JDK)' },
    @{ Path = $aapt2; What = 'Android SDK build-tools 36.0.0 (aapt2)' },
    @{ Path = $apksigner; What = 'Android SDK build-tools 36.0.0 (apksigner)' },
    @{ Path = $flutter; What = "Flutter $flutterVersion (install it with FVM)" },
    @{ Path = $flutterInfo; What = "Flutter $flutterVersion version file (the install is incomplete)" },
    @{ Path = $envFile; What = '.env.production' }
)
$missing = @($required | Where-Object { -not (Test-Path -LiteralPath $_.Path) } |
    ForEach-Object { "  $($_.What): $($_.Path)" })
if ($missing.Count -gt 0) { throw ("Cannot build. Missing:`n" + ($missing -join "`n")) }

# The folder name is only a label; this file says what is really in it.
$actualVersion = (Get-Content -LiteralPath $flutterInfo -Raw | ConvertFrom-Json).frameworkVersion
if ($actualVersion -ne $flutterVersion) {
    throw "$flutterHome holds Flutter $actualVersion, but .fvmrc asks for $flutterVersion."
}

$version = Get-PubspecVersion (Get-Content -LiteralPath (Join-Path $mobile 'pubspec.yaml') -Raw)
$versionName, $versionCode = $version.Split('+')
$settings = Get-SupabaseSettings (Get-Content -LiteralPath $envFile)

$dist = Join-Path $mobile 'dist'
$kind = if ($Bundle) { 'aab' } else { 'apk' }
$stableApk = Join-Path $dist "anchorclub-android.$kind"
$versionedApk = Join-Path $dist "anchorclub-android-$version.$kind"
Assert-VersionNotBuilt $versionedApk

# Chat alerts need the club's Firebase file (docs/chat-alerts.md). Without it the app is built all the same, without alerts.
if (Test-Path -LiteralPath (Join-Path $mobile 'android\app\google-services.json')) { Write-Host 'Chat alerts: the Firebase file is there.' }
else { Write-Warning 'Chat alerts: no android\app\google-services.json, so this build has no alerts.' }

# Recorded before the build, so it describes the source that goes into it.
$commit = Invoke-Native 'git rev-parse' { git -C $repo rev-parse HEAD }
$changes = Invoke-Native 'git status' { git -C $repo status --porcelain }
if ($changes) { $commit = "$commit with uncommitted changes" }

$privateEnv = @{
    JAVA_HOME         = $jdk
    ANDROID_HOME      = $sdk
    ANDROID_USER_HOME = (Join-Path $tools 'user')
    GRADLE_USER_HOME  = (Join-Path $tools 'gradle')
    PUB_CACHE         = (Join-Path $tools 'pub-cache')
    # The club's own key (scripts\make_key.ps1). While it isn't there the build uses the debug key and says so.
    ANCHORCLUB_KEY_PROPERTIES = (Join-Path $KeyFolder 'key.properties')
}
$previousEnv = @{}
foreach ($name in $privateEnv.Keys) {
    $previousEnv[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}

try {
    foreach ($name in $privateEnv.Keys) {
        [Environment]::SetEnvironmentVariable($name, $privateEnv[$name], 'Process')
    }

    # Removed first, so a leftover APK can never be inspected and shipped as this build.
    $builtApk = Join-Path $mobile $(if ($Bundle) { 'build\app\outputs\bundle\release\app-release.aab' } else { 'build\app\outputs\flutter-apk\app-release.apk' })
    if (Test-Path -LiteralPath $builtApk) { Remove-Item -LiteralPath $builtApk -Force }

    Push-Location -LiteralPath $mobile
    try {
        Invoke-Native 'flutter build' {
            & $flutter build $(if ($Bundle) { 'appbundle' } else { 'apk' }) --release "--dart-define=SUPABASE_URL=$($settings.Url)" "--dart-define=SUPABASE_KEY=$($settings.Key)"
        }
    }
    finally { Pop-Location }
    if (-not (Test-Path -LiteralPath $builtApk)) { throw "The build finished but $builtApk is not there." }

    if ($Bundle) {
        $manifest = Get-BundleManifest $builtApk
        foreach ($word in @('club.anchorclub.anchorclub_mobile', $versionName)) {
            if ($manifest.IndexOf($word, [System.StringComparison]::Ordinal) -lt 0) { throw "The bundle's manifest doesn't hold '$word'." }
        }
        Write-Host "Package and version: OK ($version)"
        $signers = @(Invoke-Native 'keytool -printcert' { & $keytool -printcert -jarfile $builtApk } | Where-Object { $_ -match '^\s*(Owner|SHA256):' })
        if ($signers.Count -eq 0) { throw 'The bundle is not signed.' }
        $signers | ForEach-Object { Write-Host $_ }
        # Google Play never takes the debug key, and the key of the first upload is the one members' phones expect for good.
        if ($signers -match 'CN=Android Debug') { throw 'Signed with the Android debug key. Make the club''s own key first: scripts\make_key.ps1 (docs\first-member-app.md).' }
    }
    else {
        $badging = (Invoke-Native 'aapt2 dump badging' { & $aapt2 dump badging $builtApk }) -join "`n"
        $expected = "package: name='club.anchorclub.anchorclub_mobile' versionCode='$versionCode' versionName='$versionName'"
        $package = [regex]::Match($badging, '(?m)^package:[^\r\n]*').Value
        if (-not $package.StartsWith($expected)) {
            throw "Wrong package or version in the APK.`n  expected: $expected`n  found:    $package"
        }
        Write-Host "Package and version: OK ($version)"

        $certs = @(Invoke-Native 'apksigner verify' { & $apksigner verify --print-certs $builtApk })
        $signers = @($certs | Where-Object { $_ -match 'certificate DN:' })
        if ($signers.Count -eq 0) { throw 'apksigner passed but printed no signer line.' }
        $signers | ForEach-Object { Write-Host $_ }
        # A warning, not a failure, so the same script keeps working once there is a real release key.
        if ($signers -match 'CN=Android Debug') { Write-Warning 'test build only: signed with the Android debug key.' }
    }

    # The app shows "missing config" without these, and a build succeeds even if they were left out.
    $results = @(Find-TextInApk $builtApk @($settings.Url, $settings.Key))
    if ($results.Count -eq 0) { throw 'No lib/<abi>/libapp.so in the build.' }
    $words = @{ $true = 'found'; $false = 'not found' }
    foreach ($result in $results) {
        Write-Host "$($result.Abi): URL $($words[$result.Found[0]]), key $($words[$result.Found[1]])"
    }
    if (@($results | Where-Object { $_.Found -contains $false }).Count -gt 0) {
        throw 'The Supabase settings are missing from the built app.'
    }

    New-Item -ItemType Directory -Path $dist -Force | Out-Null
    $hash = (Get-FileHash -LiteralPath $builtApk -Algorithm SHA256).Hash.ToLower()
    Copy-Item -LiteralPath $builtApk -Destination $stableApk -Force
    Write-Sha256File $stableApk $hash
    Write-Sha256File $versionedApk $hash
    # Written last: its presence is what blocks a rebuild, so a half-finished copy can be retried.
    Copy-Item -LiteralPath $builtApk -Destination $versionedApk

    $size = (Get-Item -LiteralPath $versionedApk).Length
    Write-Host ''
    Write-Host "Version: $version"
    Write-Host "Commit:  $commit"
    Write-Host "File:    $stableApk"
    Write-Host ('Size:    {0:N1} MB' -f ($size / 1MB))
    Write-Host "SHA-256: $hash"
}
finally {
    # The Gradle daemon outlives the build and holds memory and files. It is stopped with the
    # private settings still set, so only this project's daemons are addressed.
    $android = Join-Path $mobile 'android'
    if (Test-Path -LiteralPath (Join-Path $android 'gradlew.bat')) {
        try {
            Push-Location -LiteralPath $android
            try { Invoke-Native 'gradlew --stop' { & .\gradlew.bat --stop } }
            finally { Pop-Location }
        }
        catch {
            # Only a warning: throwing here would hide the error that ended the build.
            Write-Warning "Could not stop Gradle: $($_.Exception.Message)"
        }
    }
    foreach ($name in $previousEnv.Keys) {
        [Environment]::SetEnvironmentVariable($name, $previousEnv[$name], 'Process')
    }
}
