<#
Builds the release APKs, one per ABI, and writes SHA256SUMS.

  pwsh tool/build_release.ps1              # arm64 and armv7
  pwsh tool/build_release.ps1 -Abi arm64   # one ABI

Release signing comes from android/key.properties (git-ignored). The script
refuses to run without it, and checks that every APK is signed with the
official certificate, has the pubspec version code and contains only its ABI.
Output: dist/public/scanflow-<version>-<abi>.apk and dist/public/SHA256SUMS,
which lists the APKs built in this run.
#>
param(
    [ValidateSet('arm64', 'armv7')]
    [string[]] $Abi = @('arm64', 'armv7')
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$officialCertificate = '7fa9b06ba3853470bd39a549a417cd7309b937152159fab10b13a1e10f51d365'
$targets = @{
    arm64 = @{ Android = 'arm64-v8a'; Flutter = 'android-arm64' }
    armv7 = @{ Android = 'armeabi-v7a'; Flutter = 'android-arm' }
}

if (-not (Test-Path "$root/android/key.properties")) {
    throw 'android/key.properties is missing. Public APKs must be release-signed.'
}
$pubspec = Get-Content "$root/pubspec.yaml" | Where-Object { $_ -match '^version:\s*(\S+)\+(\d+)\s*$' } | Select-Object -First 1
if (-not $pubspec) { throw 'Could not read version from pubspec.yaml.' }
$null = $pubspec -match '^version:\s*(\S+)\+(\d+)\s*$'
$version = $Matches[1]
$code = $Matches[2]

$sdk = if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { "$env:LOCALAPPDATA/Android/Sdk" }
$buildTools = Get-ChildItem "$sdk/build-tools" -Directory | Sort-Object { [version]($_.Name -replace '-.*', '') } | Select-Object -Last 1
$apksigner = Join-Path $buildTools.FullName 'apksigner.bat'
$aapt2 = Join-Path $buildTools.FullName 'aapt2.exe'

$output = "$root/dist/public"
# APKs are verified here and reach $output only after every check passes.
$staging = "$root/build/release-staging"
New-Item -ItemType Directory -Force $output, $staging | Out-Null
# SHA256SUMS lists only APKs verified in this run, so a failed run leaves none.
Remove-Item "$output/SHA256SUMS" -ErrorAction SilentlyContinue
$verified = @()
Push-Location $root
try {
    foreach ($name in $Abi) {
        $target = $targets[$name]
        $file = "scanflow-$version-$name.apk"
        $apk = "$staging/$file"
        Write-Host "Building $name ($($target.Android))..."
        flutter build apk --release --target-platform $target.Flutter -P "scanflowAbi=$($target.Android)"
        if ($LASTEXITCODE -ne 0) { throw "Build failed for $name." }
        Copy-Item build/app/outputs/flutter-apk/app-release.apk $apk -Force

        $certificate = & $apksigner verify --print-certs $apk 2>$null |
            Select-String 'certificate SHA-256 digest: ([0-9a-f]+)' |
            ForEach-Object { $_.Matches[0].Groups[1].Value } | Select-Object -First 1
        if ($LASTEXITCODE -ne 0 -or $certificate -ne $officialCertificate) {
            throw "$name is not signed with the official certificate."
        }
        $badging = & $aapt2 dump badging $apk
        if ($LASTEXITCODE -ne 0) { throw "Could not read $name with aapt2." }
        if (-not ($badging -match "versionCode='$code' versionName='$version'")) {
            throw "$name does not have version $version ($code)."
        }
        $abis = ($badging | Select-String "^native-code: (.*)$").Matches.Groups[1].Value
        if ($abis.Trim() -ne "'$($target.Android)'") {
            throw "$name contains native code for: $abis"
        }
        Move-Item $apk "$output/$file" -Force
        $verified += "$output/$file"
        Write-Host "  $([math]::Round((Get-Item "$output/$file").Length / 1MB, 2)) MiB, verified."
    }
} finally {
    Pop-Location
}

$sums = $verified | Sort-Object | ForEach-Object {
    "$((Get-FileHash $_ -Algorithm SHA256).Hash.ToLower())  $(Split-Path $_ -Leaf)"
}
# LF line endings, so `sha256sum -c` works on every platform.
[IO.File]::WriteAllText("$output/SHA256SUMS", (($sums -join "`n") + "`n"))
Get-Content "$output/SHA256SUMS"
