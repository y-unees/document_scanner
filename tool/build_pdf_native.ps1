param(
  [Parameter(Mandatory)][string]$Inputs,
  [Parameter(Mandatory)][ValidateSet('arm64-v8a','armeabi-v7a','x86_64')][string]$Abi,
  [string]$Sdk = "$env:LOCALAPPDATA/Android/Sdk"
)

$ErrorActionPreference = 'Stop'
$project = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$dependency = (Resolve-Path -LiteralPath $Inputs).Path
$work = Join-Path $project ".dart_tool/scanflow-pdf-$Abi"
$source = Join-Path $project 'android/app/src/main/cpp'
$qpdf = Join-Path $dependency 'qpdf-12.4.2.tar.gz'
$ocr = Join-Path $dependency 'tess-4.9.0.aar'
$jpeg = Join-Path $dependency 'jpegsrc.v9f.tar.gz'

function AssertHash([string]$File, [string]$Expected) {
  if ((Get-FileHash -LiteralPath $File).Hash -ne $Expected) {
    throw "Unexpected dependency SHA-256: $File"
  }
}
AssertHash $qpdf '88DDEB5F25C6E9156F3113FC3994D3A5E0CDFEEE398CD09DD00FABC9DAC9F573'
AssertHash $ocr 'BCE5D6413A1A5AE3D7240033FBBC851BA3217D0A08D9769400E17A077F42CB2A'
AssertHash $jpeg '04705C110CB2469CAA79FB71FBA3D7BF834914706E9641A4589485C1F832565B'

New-Item -ItemType Directory -Path $work -Force | Out-Null
& tar.exe -xf $qpdf -C $work
if ($LASTEXITCODE) { throw 'Could not extract qpdf.' }
& tar.exe -xf $jpeg -C $work jpeg-9f/jconfig.txt jpeg-9f/jpeglib.h jpeg-9f/jmorecfg.h
if ($LASTEXITCODE) { throw 'Could not extract the IJG headers.' }
Copy-Item -LiteralPath "$work/jpeg-9f/jconfig.txt" -Destination "$work/jpeg-9f/jconfig.h"
$archive = [IO.Compression.ZipFile]::OpenRead($ocr)
try {
  [IO.Compression.ZipFileExtensions]::ExtractToFile(
    $archive.GetEntry("jni/$Abi/libjpeg.so"), "$work/libjpeg.so", $true
  )
} finally {
  $archive.Dispose()
}

$cmake = "$Sdk/cmake/3.22.1/bin/cmake.exe"
$toolchain = "$Sdk/ndk/28.2.13676358/build/cmake/android.toolchain.cmake"
& $cmake -G Ninja -S $source -B "$work/build" `
  "-DCMAKE_MAKE_PROGRAM=$Sdk/cmake/3.22.1/bin/ninja.exe" `
  "-DCMAKE_TOOLCHAIN_FILE=$toolchain" "-DANDROID_ABI=$Abi" `
  -DANDROID_PLATFORM=android-24 -DANDROID_STL=c++_static -DCMAKE_BUILD_TYPE=Release `
  "-DSCANFLOW_QPDF_ROOT=$work/qpdf-12.4.2" `
  "-DLIBJPEG_H_PATH=$work/jpeg-9f" "-DLIBJPEG_LIB_PATH=$work/libjpeg.so"
if ($LASTEXITCODE) { throw "Configuration failed for $Abi." }
& $cmake --build "$work/build" --target scanflow_pdf --parallel 3
if ($LASTEXITCODE) { throw "Compilation failed for $Abi." }
$destination = Join-Path $project "android/app/src/main/jniLibs/$Abi"
New-Item -ItemType Directory -Path $destination -Force | Out-Null
$binary = "$work/build/libscanflow_pdf.so"
& "$Sdk/ndk/28.2.13676358/toolchains/llvm/prebuilt/windows-x86_64/bin/llvm-strip.exe" --strip-unneeded $binary
if ($LASTEXITCODE) { throw "Could not strip the release library for $Abi." }
Copy-Item -LiteralPath $binary -Destination $destination -Force
Get-FileHash -LiteralPath "$destination/libscanflow_pdf.so"
