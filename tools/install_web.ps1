# Builds the web version, puts it in XAMPP and makes a Desktop shortcut.
# Run it again after every change to the code:
#   powershell -ExecutionPolicy Bypass -File tools\install_web.ps1
$ErrorActionPreference = 'Stop'
$project = Split-Path $PSScriptRoot
$htdocs = 'C:\xampp\htdocs'
$target = Join-Path $htdocs 'climaguard'
Set-Location $project

if (-not (Test-Path $htdocs)) { throw "XAMPP not found: $htdocs" }
if ((Test-Path $target) -and -not (Test-Path "$target\flutter_bootstrap.js")) {
    throw "$target already exists and is not the ClimaGuard web version. Nothing was changed."
}

flutter build web --release --base-href /climaguard/ --no-web-resources-cdn
if ($LASTEXITCODE -ne 0) { throw 'flutter build web failed. Nothing was changed in XAMPP.' }

if (Test-Path $target) { Remove-Item $target -Recurse -Force }
Copy-Item "$project\build\web" $target -Recurse
Set-Content "$target\.htaccess" 'AddType application/wasm .wasm' -Encoding ascii
Copy-Item "$project\climaguard_api" $htdocs -Recurse -Force

$desktop = [Environment]::GetFolderPath('Desktop')
$shell = New-Object -ComObject WScript.Shell
$shortcut = $shell.CreateShortcut((Join-Path $desktop 'ClimaGuard.lnk'))
$shortcut.TargetPath = Join-Path $PSScriptRoot 'ClimaGuard.bat'
$shortcut.WorkingDirectory = $PSScriptRoot
$shortcut.WindowStyle = 7
$icon = "$project\windows\runner\resources\app_icon.ico"
if (Test-Path $icon) { $shortcut.IconLocation = $icon }
$shortcut.Save()
Write-Host "Done. Open ClimaGuard from the Desktop: $desktop"
