$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
dotnet publish NextPhoneLink.csproj -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -o ../dist/windows
if ($LASTEXITCODE -ne 0) { throw 'Windows publish failed' }
Write-Host 'Output: dist/windows/NextPhoneLink.exe'
