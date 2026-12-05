# 실제 지게차 에셋을 game/assets/forklift/로 복사하고 res:// 경로를 바꾼다(A0-07). 외부 폴더는 읽기만 한다.
$ErrorActionPreference = "Stop"
$game = Split-Path -Parent $PSScriptRoot
$src = Join-Path (Split-Path -Parent $game) "Godot 지게차 에셋"
$dst = Join-Path $game "assets\forklift"
if (-not (Test-Path $src)) { throw "source not found: $src" }
New-Item -ItemType Directory -Force (Join-Path $dst "meshes"), (Join-Path $dst "modules") | Out-Null
Copy-Item (Join-Path $src "meshes\*.glb") (Join-Path $dst "meshes") -Force
Copy-Item (Join-Path $src "modules\*.tscn") (Join-Path $dst "modules") -Force
Copy-Item (Join-Path $src "forklift.tscn"), (Join-Path $src "forklift_rig.gd") $dst -Force
$utf8 = New-Object System.Text.UTF8Encoding($false)
$files = @(Get-ChildItem (Join-Path $dst "modules") -Filter *.tscn) + @(Get-Item (Join-Path $dst "forklift.tscn"))
foreach ($f in $files) {
    $text = [System.IO.File]::ReadAllText($f.FullName)
    $text = $text.Replace("res://meshes/", "res://assets/forklift/meshes/")
    $text = $text.Replace("res://modules/", "res://assets/forklift/modules/")
    $text = $text.Replace("res://forklift_rig.gd", "res://assets/forklift/forklift_rig.gd")
    $text = [regex]::Replace($text, ' uid="uid://[a-z0-9]+"', '')
    [System.IO.File]::WriteAllText($f.FullName, $text, $utf8)
}
Write-Output ("synced {0} scene files to {1}" -f $files.Count, $dst)
