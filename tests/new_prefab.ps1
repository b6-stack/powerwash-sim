param(
    [Parameter(Mandatory = $true)][string]$Name,
    [string]$Category = "props"
)

$ErrorActionPreference = "Stop"
$safeName = $Name.ToLower().Replace(" ", "_").Replace("-", "_")
$destDir = Join-Path $PSScriptRoot "..\prefabs\$Category"
$destPath = Join-Path $destDir "$safeName.tscn"
$tmplPath = Join-Path $PSScriptRoot "..\prefabs\_template\cleanable_prefab.tscn"

if (Test-Path $destPath) {
    Write-Error "Prefab already exists: $destPath"
}

New-Item -ItemType Directory -Force -Path $destDir | Out-Null
$content = Get-Content -Path $tmplPath -Raw -Encoding UTF8
$pascal = ($safeName -split "_" | ForEach-Object { if ($_.Length -gt 0) { $_.Substring(0,1).ToUpper() + $_.Substring(1) } }) -join ""
$content = $content.Replace('name="CleanablePrefabTemplate"', "name=""$pascal""")
$content = $content.Replace('prefab_id = "template_prop"', "prefab_id = ""$safeName""")
$content = $content.Replace('surface_title = "Template Body"', "surface_title = ""$pascal Body""")
Set-Content -Path $destPath -Value $content -Encoding UTF8 -NoNewline
Write-Host "Created prefab: res://prefabs/$Category/$safeName.tscn"
Write-Host "Test it with:"
Write-Host "  & 'D:\ProgrammingRepo\Godot\Godot_v4.7.2-stable_win64_console.exe' --headless --path 'd:\ProgrammingRepo\PowerWash' --script res://tests/prefab_harness.gd -- res://prefabs/$Category/$safeName.tscn"
