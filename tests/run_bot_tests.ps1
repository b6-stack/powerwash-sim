param(
    [string[]]$Levels = @("backyard", "pool_estate"),
    [switch]$All,
    [int]$MaxFrames = 180000,
    [int]$StallFrames = 18000,
    [string]$GodotPath = "D:\ProgrammingRepo\Godot\Godot_v4.7.2-stable_win64_console.exe"
)

$proj = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$extra = @("--max-frames", "$MaxFrames", "--stall-frames", "$StallFrames")
if ($All) { $extra += "--all" }

# Each level writes its own tests/cache_<level>.json so parallel runs never race or overwrite each other!
$jobs = @()
foreach ($lvl in $Levels) {
    $jobs += Start-Job -ScriptBlock {
        param($g, $p, $l, $ex)
        & $g --headless --path $p --script "res://tests/bot_harness.gd" -- $l @ex 2>&1 |
            Where-Object { $_ -match "^\[|^\s+FAIL|SCRIPT ERROR|ERROR:" }
    } -ArgumentList $GodotPath, $proj, $lvl, $extra
}
$jobs | Wait-Job | Receive-Job
$jobs | Remove-Job
