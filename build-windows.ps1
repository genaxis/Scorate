$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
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
        return
    }
}
flutter.bat build windows --release --no-pub
if ($LASTEXITCODE) { throw 'Compilation failed' }
