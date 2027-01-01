param([switch]$PackageOnly)

$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

function Publish-Scorate {
    $release = Join-Path $PSScriptRoot 'build\windows\x64\runner\Release'
    $version = (Select-String -Path pubspec.yaml -Pattern '^version:\s+(\S+)').Matches[0].Groups[1].Value
    $exe = Get-Item "$release\Scorate.exe"
    if (!$version -or $exe.VersionInfo.ProductVersion -ne $version) {
        throw "Expected Scorate $version, found $($exe.VersionInfo.ProductVersion). Rebuild before packaging."
    }
    if (!(Test-Path "$release\data\app.so") -or !(Test-Path "$release\flutter_windows.dll")) {
        throw 'Incomplete Flutter release'
    }
    # Only package build outputs. Never archive files from an existing installation.
    $dist = Join-Path $PSScriptRoot 'dist\Scorate'
    New-Item -ItemType Directory -Force -Path $dist | Out-Null
    Copy-Item "$release\*" -Destination $dist -Recurse -Force
    Copy-Item README.md -Destination $dist -Force
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $archive = Join-Path $PSScriptRoot 'build\Scorate-Windows-x64.zip'
    $temp = "$archive.$([guid]::NewGuid()).tmp"
    try {
        $zip = [IO.Compression.ZipFile]::Open($temp, [IO.Compression.ZipArchiveMode]::Create)
        try {
            foreach ($file in Get-ChildItem $release -Recurse -File) {
                $entry = $file.FullName.Substring($release.Length + 1).Replace('\', '/')
                [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $file.FullName, $entry)
            }
        } finally {
            $zip.Dispose()
        }
        Move-Item $temp -Destination $archive -Force
    } finally {
        if (Test-Path $temp) { Remove-Item $temp }
    }
    Write-Output "Scorate $version packaged in $archive"
}

if ($PackageOnly) {
    Publish-Scorate
    return
}
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
if (Test-Path .tools/flutter/bin/flutter.bat) {
    $env:Path = "$PSScriptRoot\.tools\flutter\bin;$env:Path"
    $env:PUB_CACHE = "$PSScriptRoot\.tools\pub"
}
flutter.bat pub get
if ($LASTEXITCODE) { throw 'Dependency resolution failed' }
flutter.bat test --no-pub -r expanded
if ($LASTEXITCODE) { throw 'Tests failed' }
$cmake = "$PSScriptRoot\.tools\cmake\cmake\data\bin\cmake.exe"
if (Test-Path $cmake) {
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    $vs = & $vswhere -products '*' -version '[17.0,18.0)' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -latest -property installationPath
    if ($vs) {
        flutter.bat build windows --config-only --release --no-pub
        if (!(Test-Path windows/flutter/ephemeral/generated_config.cmake)) { throw 'Missing Flutter configuration' }
        & $cmake -S windows -B build/windows/x64 -G 'Visual Studio 17 2022' -A x64 "-DCMAKE_GENERATOR_INSTANCE=$($vs.Replace('\','/'))"
        if ($LASTEXITCODE) { throw 'CMake configuration failed' }
        & $cmake --build build/windows/x64 --config Release --target INSTALL
        if ($LASTEXITCODE) { throw 'Compilation failed' }
        Publish-Scorate
        return
    }
}
flutter.bat build windows --release --no-pub
if ($LASTEXITCODE) { throw 'Compilation failed' }
Publish-Scorate
