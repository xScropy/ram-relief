# Installs RAM Relief for the current user, or removes it with -Uninstall. No admin rights needed.
param(
    [switch]$Uninstall,
    [string]$Target = (Join-Path $env:LOCALAPPDATA 'Programs\RAM Relief'),
    [string]$StartupFolder = [Environment]::GetFolderPath('Startup'),
    [string]$MenuFolder = [Environment]::GetFolderPath('Programs')
)
$ErrorActionPreference = 'Stop'

$exe = Join-Path $Target 'RamReliefTray.exe'
$links = @((Join-Path $StartupFolder 'RAM Relief.lnk'), (Join-Path $MenuFolder 'RAM Relief.lnk'))
$files = @('RamRelief.ps1', 'RamRelief.cmd', 'RamRelief.ico', 'RamReliefTray.cs', 'Setup.ps1', 'Uninstall.cmd')

# Only the copy that belongs to this install.
foreach ($process in @(Get-Process RamReliefTray -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe })) {
    Stop-Process -Id $process.Id -Force
    [void]$process.WaitForExit(5000)
}

if ($Uninstall) {
    $installed = $files + @('RamReliefTray.exe', 'RamRelief.disliked.txt') | ForEach-Object { Join-Path $Target $_ }
    foreach ($path in $links + $installed) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
    }
    if ((Test-Path -LiteralPath $Target) -and -not (Get-ChildItem -LiteralPath $Target -Force)) { Remove-Item -LiteralPath $Target }
    Write-Host 'RAM Relief was removed.'
    return
}

[void](New-Item -ItemType Directory -Force -Path $Target)
if ((Resolve-Path -LiteralPath $Target).Path -ne $PSScriptRoot) {
    foreach ($file in $files) { Copy-Item -LiteralPath (Join-Path $PSScriptRoot $file) -Destination $Target -Force }
    $list = Join-Path $PSScriptRoot 'RamRelief.disliked.txt'
    if ((Test-Path -LiteralPath $list) -and -not (Test-Path -LiteralPath (Join-Path $Target 'RamRelief.disliked.txt'))) {
        Copy-Item -LiteralPath $list -Destination $Target
    }
}

# Built here with the C# compiler that ships with Windows, so no ready-made .exe has to be trusted.
$compiler = Join-Path ([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory()) 'csc.exe'
$output = & $compiler /nologo /optimize /target:winexe "/out:$exe" "/win32icon:$(Join-Path $Target 'RamRelief.ico')" `
    /r:System.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll (Join-Path $Target 'RamReliefTray.cs')
if ($LASTEXITCODE -ne 0) { throw "Could not build the tray icon:`n$($output -join "`n")" }

$shell = New-Object -ComObject WScript.Shell
foreach ($link in $links) {
    $shortcut = $shell.CreateShortcut($link)
    $shortcut.TargetPath = $exe
    $shortcut.Arguments = if ($link -eq $links[0]) { '--tray' } else { '' }
    $shortcut.WorkingDirectory = $Target
    $shortcut.Save()
}

Start-Process -FilePath $exe -ArgumentList '--tray'
Write-Host 'RAM Relief is installed. Its icon is next to the clock. Press Ctrl+Alt+R to open it.'
