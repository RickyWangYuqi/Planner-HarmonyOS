#requires -Version 7.0
param(
    [ValidateSet('phone', 'tablet', 'all')]
    [string]$Edition = 'all'
)

$ErrorActionPreference = 'Stop'
$browser = @(
    "$env:ProgramFiles\Google\Chrome\Application\chrome.exe"
    "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
) | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
if (!$browser) { throw '请先安装 Chrome 或 Edge。' }

$workRoot = Join-Path (Split-Path $PSScriptRoot -Parent) '.codex-temp'
$work = Join-Path $workRoot ('store-' + [Guid]::NewGuid().ToString('N'))
$profile = Join-Path $work 'profile'
New-Item -ItemType Directory -Path $work | Out-Null

function Export-Poster {
    param([string]$Page, [string]$Target, [int]$Width, [int]$Height)
    $uri = [Uri]::new((Resolve-Path -LiteralPath $Page).ProviderPath).AbsoluteUri
    $options = @(
        '--headless=new', '--no-first-run', '--no-default-browser-check', '--disable-gpu'
        '--disable-background-networking', '--hide-scrollbars', '--force-color-profile=srgb'
        '--force-device-scale-factor=1', '--virtual-time-budget=2000'
        "--window-size=$Width,$Height", "--user-data-dir=""$profile""", "--screenshot=""$Target""", $uri
    )
    $run = Start-Process -FilePath $browser -WindowStyle Hidden -ArgumentList $options -Wait -PassThru -RedirectStandardError (Join-Path $work 'chrome.log')
    if ($run.ExitCode -ne 0 -or !(Test-Path -LiteralPath $Target)) { throw "导出失败 $Page" }
    $image = [System.Drawing.Image]::FromFile($Target)
    try {
        if ($image.Width -ne $Width -or $image.Height -ne $Height -or
            $image.RawFormat.Guid -ne [System.Drawing.Imaging.ImageFormat]::Png.Guid) {
            throw "图片格式或尺寸不符合配置 $Page"
        }
    } finally {
        $image.Dispose()
    }
    $bytes = (Get-Item -LiteralPath $Target).Length
    if ($bytes -gt 5000000 -or $bytes -lt 100000) { throw "图片大小异常 $Target ($bytes 字节)" }
    Write-Host "$(Split-Path $Target -Leaf)   $Width × $Height   $bytes B"
    [ordered]@{ file = Split-Path $Target -Leaf; width = $Width; height = $Height; bytes = $bytes; sha256 = (Get-FileHash -LiteralPath $Target).Hash }
}

function Export-Edition {
    param([string]$Folder)
    $dir = Join-Path $PSScriptRoot $Folder
    $design = Join-Path $dir '设计源文件'
    $meta = Get-Content -LiteralPath (Join-Path $design '排版配置.json') -Raw | ConvertFrom-Json
    if ($meta.artboards.Count -ne 8 -or $meta.archive -ne "序笺-$($meta.edition)应用介绍图-V1.5.0.zip" -or
        $meta.edition -notin @('手机版', '平板版')) { throw '请核对排版配置。' }
    $dest = Join-Path $work $meta.edition
    New-Item -ItemType Directory -Path $dest | Out-Null
    $checks = @()
    foreach ($art in $meta.artboards) {
        $name = $art.name
        $prefix = '{0:D2}-' -f ($checks.Count + 1)
        if (!$name.StartsWith($prefix) -or $name -match '[\\/]') { throw "请核对文件名和顺序 $name" }
        foreach ($source in $art.sources) {
            if (!(Test-Path -LiteralPath (Join-Path $dir "原始截图/$source") -PathType Leaf)) { throw "缺少素材 $source" }
        }
        $checks += Export-Poster (Join-Path $design "$name.html") (Join-Path $dest "$name.png") ($meta.pixelSize[0]) ($meta.pixelSize[1])
    }
    # 总览的相对路径指向上层目录，先在临时目录内引用本次的成品。
    $preview = Join-Path $dest '设计源文件'
    New-Item -ItemType Directory -Path $preview | Out-Null
    foreach ($res in '00-总览.html', '海报.css') {
        Copy-Item -LiteralPath (Join-Path $design $res) -Destination $preview
    }
    $overview = Export-Poster (Join-Path $preview '00-总览.html') (Join-Path $dest '00-总览.png') ($meta.overviewSize[0]) ($meta.overviewSize[1])
    $archive = Join-Path $work $meta.archive
    $zip = [IO.Compression.ZipFile]::Open($archive, 'Create', [Text.Encoding]::UTF8)
    try {
        foreach ($item in $checks) {
            $entry = $zip.CreateEntry($item.file, 'Optimal')
            $entry.LastWriteTime = [DateTimeOffset]::new(2026, 12, 30, 0, 0, 0, [TimeSpan]::Zero)
            $stream = $entry.Open()
            try {
                $stream.Write([IO.File]::ReadAllBytes((Join-Path $dest $item.file)))
            } finally {
                $stream.Dispose()
            }
        }
    } finally {
        $zip.Dispose()
    }
    $checks += $overview
    foreach ($item in $checks) {
        Copy-Item -LiteralPath (Join-Path $dest $item.file) -Destination $dir -Force
    }
    $checks | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $design '导出校验.json') -Encoding utf8
    Copy-Item -LiteralPath $archive -Destination (Split-Path $dir -Parent) -Force
}

try {
    Add-Type -AssemblyName System.Drawing
    if ($Edition -ne 'tablet') { Export-Edition '01手机版/手机版-V1.5.0' }
    if ($Edition -ne 'phone') { Export-Edition '02平板版/平板版-V1.5.0' }
} finally {
    $actual = (Resolve-Path -LiteralPath $work).ProviderPath
    if ($actual -eq $work -and (Split-Path $actual -Parent) -eq $workRoot -and
        (Split-Path $actual -Leaf) -match '^store-[0-9a-f]{32}$' -and
        !(Get-Item -Force -LiteralPath $workRoot).LinkType -and !(Get-Item -Force -LiteralPath $actual).LinkType) {
        Remove-Item -LiteralPath $actual -Recurse -Force
    }
}
