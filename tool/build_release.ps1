# Builds the RELEASE APK the way it must always be built, and puts everything
# that belongs to that version into ONE folder you can archive:
#
#   pwsh tool/build_release.ps1
#
#   releases/<version>/
#     souqi-<version>-universal.apk  arm + arm64: every real phone
#     souqi-<version>-arm64.apk      arm64 only: smaller, for 64-bit phones
#     symbols/                       Dart debug symbols (--split-debug-info),
#                                    for BOTH APKs
#     mapping.txt                    R8's name map of the Android side
#     build-info.txt                 date, git commit, Flutter version,
#                                    certificate, sizes, SHA-256s
#
# ONE build. The arm64 APK is the universal one without its 32-bit libraries,
# signed again (New-AbiApk in release_common.ps1): the same compiled app byte
# for byte, so the one symbols folder serves both, and the same version code,
# so either installs over the other (never "--split-per-abi", whose APKs get
# different version codes and cannot update each other).
#
# KEEP THAT FOLDER FOR EVERY VERSION YOU HAND OUT. The stack traces in a
# customer's error log (Settings -> About -> Share error log) are obfuscated;
# they can only be read with the symbols of the SAME build:
#
#   flutter symbolize -i souqi-error-log.txt -d releases/<version>/symbols/app.android-arm64.symbols
#
# What it does:
# - refuses to build unless android/key.properties points at the release
#   keystore AND that keystore's certificate is the one in
#   expectedSigningCertSha256 (lib/core/licensing/license_keys.dart) — an APK
#   signed with any other key shows a different request code on every phone
#   and refuses to sell;
# - "--obfuscate" renames every Dart class and function in the binary, which
#   makes the licensing code harder to find and patch;
# - "--split-debug-info" takes the symbols out of the APK into the folder
#   above;
# - fails if a libapp.so in either APK still has .debug_* (DWARF) sections;
# - checks the certificate, the ABIs and the alignment of both APKs, and that
#   their arm64 libapp.so is the same file.
#
# -AllowDebugSigning   builds without the release key (signed with the debug
#                      key) to look at the size or try the build on your own
#                      phone. Such an APK NEVER goes to a customer: it reports
#                      itself as modified and does not sell. Its folder is
#                      releases/<version>-UNSIGNED/.
#
# Do not run it while "flutter test" is running: both regenerate the l10n
# files. Extra arguments are passed on to "flutter build apk".

[CmdletBinding()]
param(
    [switch]$AllowDebugSigning,
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$FlutterArgs
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
. (Join-Path $PSScriptRoot 'release_common.ps1')

# ---- The version ---------------------------------------------------------
$versionLine = Select-String -Path pubspec.yaml -Pattern '^version:\s*(\S+)' | Select-Object -First 1
if (-not $versionLine) { throw 'no version in pubspec.yaml' }
$version = $versionLine.Matches[0].Groups[1].Value

# ---- The keys ------------------------------------------------------------
$keysFile = 'lib/core/licensing/license_keys.dart'
$publicKey = Get-DartConstant $keysFile 'licensePublicKeyHex'
$expected = Get-DartConstant $keysFile 'expectedSigningCertSha256'
if (-not $publicKey) {
    throw 'licensePublicKeyHex is empty: this build could not accept any activation code.'
}

$keystore = Get-ReleaseKeystore
if ($keystore) {
    $actual = Get-KeystoreSha256 $keystore
    if (-not $expected) {
        throw "expectedSigningCertSha256 is empty. Run:  pwsh tool/seal_release.ps1"
    }
    if ($actual -ne $expected) {
        throw @"
The release keystore does not match expectedSigningCertSha256.
  keystore : $actual
  expected : $expected
An APK signed with this keystore would refuse to sell on every phone.
Use the ORIGINAL keystore. (Only before the very first release: pwsh tool/seal_release.ps1 -Force)
"@
    }
    $out = "releases/$version"
    Write-Host "Release key: $($keystore.StoreFile)  (certificate matches)" -ForegroundColor Green
}
elseif ($AllowDebugSigning) {
    $out = "releases/$version-UNSIGNED"
    Write-Warning 'NO RELEASE KEY: this APK is signed with the DEBUG key. It reports itself as modified and does not sell. NEVER hand it to a customer.'
}
else {
    throw @'
android/key.properties was not found: there is no release key to sign with.
Create the keystore and key.properties first (README.md, "The release keystore"),
then:  pwsh tool/seal_release.ps1
(To build without it, only to look at the size:  pwsh tool/build_release.ps1 -AllowDebugSigning)
'@
}

if (Get-Process -Name flutter_tester -ErrorAction SilentlyContinue) {
    throw '"flutter test" is running. Wait for it: both regenerate the l10n files.'
}

# ---- The build -----------------------------------------------------------
# apksigner and zipalign make the arm64 APK: checked before a 5-minute build.
$buildTools = Get-BuildToolsDir
if (-not $buildTools) {
    throw 'Android SDK build-tools with apksigner and zipalign were not found (ANDROID_HOME, or sdk.dir in android/local.properties).'
}

$symbols = "$out/symbols"
New-Item -ItemType Directory -Force $symbols | Out-Null

# arm + arm64 = every real phone. x86_64 (emulators) is left out: it would
# add a third copy of the engine and of the app to the APK.
$buildArgs = @(
    'build', 'apk', '--release',
    '--obfuscate', "--split-debug-info=$symbols",
    '--target-platform', 'android-arm,android-arm64'
) + $FlutterArgs
& flutter @buildArgs
if ($LASTEXITCODE -ne 0) { throw "flutter build failed ($LASTEXITCODE)" }

$built = 'build/app/outputs/flutter-apk/app-release.apk'
if (-not (Test-Path $built)) { throw "no APK at $built" }

# An APK of an earlier run of this script under the old single name would
# sit next to the two new ones and be taken for one of them.
$oldName = "$out/souqi-$version.apk"
if (Test-Path $oldName) {
    Remove-Item $oldName -Force
    Write-Host "Removed the old single APK $oldName" -ForegroundColor Yellow
}

$universal = "$out/souqi-$version-universal.apk"
$arm64 = "$out/souqi-$version-arm64.apk"
Copy-Item $built $universal -Force
New-AbiApk -source $universal -target $arm64 -keep @('arm64-v8a') -keystore $keystore -buildTools $buildTools

$mapping = 'build/app/outputs/mapping/release/mapping.txt'
if (Test-Path $mapping) { Copy-Item $mapping "$out/mapping.txt" -Force }
else { Write-Warning "no R8 mapping at $mapping" }

# ---- Check what was built --------------------------------------------------
$apks = @(
    [pscustomobject]@{ Path = $universal; Abis = @('arm64-v8a', 'armeabi-v7a') },
    [pscustomobject]@{ Path = $arm64; Abis = @('arm64-v8a') }
)
foreach ($apk in $apks) {
    # The "unobfuscated DWARF debugging information, use --strip" warning
    # above is about gen_snapshot's own file, which the Android build strips.
    # Checked here, in what goes out.
    $strippedLibs = Assert-ApkLibappStripped $apk.Path
    Write-Host "$(Split-Path $apk.Path -Leaf): no DWARF debug info in $($strippedLibs -join ', ')" -ForegroundColor Green

    $abis = Get-ApkAbis $apk.Path
    if (($abis -join ',') -ne ($apk.Abis -join ',')) {
        throw "$($apk.Path) carries the ABIs $($abis -join ', '), not $($apk.Abis -join ', ')."
    }

    $cert = Get-ApkSha256 $apk.Path
    if (-not $cert) { throw "apksigner could not read the certificate of $($apk.Path)." }
    if ($keystore -and $cert -ne $expected) {
        throw "$($apk.Path) is signed with $cert, not with the release key. Do not hand it out."
    }
    $apk | Add-Member Cert $cert
    $apk | Add-Member Size (Get-Item $apk.Path).Length
    $apk | Add-Member Sha ((Get-FileHash $apk.Path -Algorithm SHA256).Hash.ToLower())
}
if ($apks[0].Cert -ne $apks[1].Cert) {
    throw 'The two APKs are signed with different certificates: neither could update the other.'
}
# The same compiled app in both: what makes one symbols folder enough.
$lib = 'lib/arm64-v8a/libapp.so'
$libUniversal = Get-ApkEntrySha256 $universal $lib
if (-not $libUniversal -or $libUniversal -ne (Get-ApkEntrySha256 $arm64 $lib)) {
    throw "The two APKs do not carry the same $lib."
}

$commit = (& git rev-parse --short HEAD 2>$null)
$dirty = if (& git status --porcelain 2>$null) { ' (with uncommitted changes)' } else { '' }
$flutterVersion = (& flutter --version 2>$null | Select-Object -First 1)
$signedWith = if ($keystore) { 'the release key' } else { 'the DEBUG key - NOT FOR CUSTOMERS' }
function Format-Size($bytes) { "$bytes bytes ($([math]::Round($bytes / 1MB, 1)) MB)" }
@"
Souqi $version
Built:        $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')
Git commit:   $commit$dirty
Flutter:      $flutterVersion
Signed with:  $signedWith
Certificate:  $($apks[0].Cert)

souqi-$version-universal.apk   armeabi-v7a, arm64-v8a - every real phone
  size:       $(Format-Size $apks[0].Size)
  SHA-256:    $($apks[0].Sha)
souqi-$version-arm64.apk       arm64-v8a only - 64-bit phones
  size:       $(Format-Size $apks[1].Size)
  SHA-256:    $($apks[1].Sha)

Both carry the same app (libapp.so arm64 SHA-256 $libUniversal) and the
same version code: either installs over the other.

To read an obfuscated stack trace from this build (either APK):
  flutter symbolize -i <error log> -d symbols/app.android-arm64.symbols
  (app.android-arm.symbols for a 32-bit phone)
"@ | Set-Content -Encoding utf8 "$out/build-info.txt"

Write-Host ''
Write-Host "Universal: $universal   ($([math]::Round($apks[0].Size / 1MB, 1)) MB)"
Write-Host "arm64:     $arm64   ($([math]::Round($apks[1].Size / 1MB, 1)) MB)"
Write-Host "Symbols:   $symbols   (both APKs)"
Write-Host "Folder:    $out   <- archive this whole folder with the release"
if (-not $keystore) {
    Write-Warning 'Signed with the DEBUG key: not for customers.'
}
