# Runs the D3D12VA checks with the official DLL (types forced by GOZEN_TEST_HW) from an interactive desktop session and writes the results to d3d12_result.txt.
$T = "$HOME\gozen-test"
$G = "$T\godot\Godot_v4.8-stable_win64_console.exe"
$P = "$T\proj"
$out = "$T\d3d12_result.txt"
"D3D12VA test $(Get-Date -Format s)" | Set-Content $out
$env:GOZEN_TEST_HW = "d3d12va"
& $G --headless --path $P --script res://devices.gd 2>&1 | ForEach-Object { "$_" } | Add-Content $out
foreach ($f in "perf_h264.mp4", "hevc10.mp4", "h264_high10.mp4", "av1.mkv") {
    $env:GOZEN_FILE = "$T\media\$f"; $env:GOZEN_FRAMES = "150"; $env:GOZEN_DEBUG = "1"
    & $G --headless --path $P --script res://hw.gd 2>&1 | ForEach-Object { "$_" } | Select-String -Pattern "^RESULT|GoZenVideo: Decoder|D3D12VA|d3d12va|Reference|rror" | ForEach-Object { "$_" } | Add-Content $out
}
$env:GOZEN_DEBUG = ""
$env:GOZEN_FILE = "$T\media\perf_h264.mp4"; $env:HW_DEVICE = "d3d12va"
& $G --headless --path $P --script res://toggle.gd 2>&1 | ForEach-Object { "$_" } | Select-String -Pattern "TOGGLE|rror" | ForEach-Object { "$_" } | Add-Content $out
"DONE" | Add-Content $out
Get-Content $out
