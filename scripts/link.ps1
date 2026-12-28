# Links the addon folder into the game, so edits here are what the game loads.
# Run once: powershell -ExecutionPolicy Bypass -File scripts\link.ps1
param(
    [string]$Game = "C:\Program Files (x86)\World of Warcraft\_forever_"
)

$source = Join-Path (Split-Path $PSScriptRoot -Parent) "GuildManager"
$addons = Join-Path $Game "Interface\AddOns"
$link = Join-Path $addons "GuildManager"

if (-not (Test-Path $addons)) {
    Write-Error "AddOns folder not found: $addons. Pass the game folder with -Game."
    exit 1
}
if (Test-Path $link) {
    Write-Host "Already there, nothing changed: $link"
    exit 0
}
New-Item -ItemType Junction -Path $link -Target $source | Out-Null
Write-Host "Linked $link -> $source"
