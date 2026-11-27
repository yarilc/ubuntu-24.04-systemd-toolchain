[CmdletBinding()]
param(
    [string] $Machine = 'podman-machine-default'
)

$ErrorActionPreference = 'Stop'

function ConvertTo-ShellWord([string] $Text) {
    return "'" + $Text.Replace("'", "'\''") + "'"
}

$version = '1.0.0'
$image = "localhost/ubuntu-2404-systemd:$version"
if (-not $env:LOCALAPPDATA) {
    throw 'LOCALAPPDATA is required to write the toolchain recipe.'
}
$recipeDirectory = Join-Path $env:LOCALAPPDATA 'ubuntu-2404-systemd-toolchain'
$recipePath = Join-Path $recipeDirectory "ubuntu-2404-systemd-$version.json"

if ($PSScriptRoot -notmatch '^([A-Za-z]):[\\/](.*)$') {
    throw 'Place the checkout on a local Windows drive so the Podman Machine can read it.'
}
$machineKit = '/mnt/' + $Matches[1].ToLowerInvariant() + '/' + $Matches[2].Replace('\', '/')
$podman = (Get-Command podman.exe -CommandType Application -ErrorAction Stop).Source
$engine = & $podman --connection $Machine info --format '{{.Host.OS}} {{.Host.Security.Rootless}}'
if ($LASTEXITCODE -ne 0) {
    throw "Could not query Podman Machine $Machine. Check that it is running."
}
if (([string]$engine).Trim() -cne 'linux true') {
    throw "Select the rootless Podman Machine used by the sandbox wrapper."
}

$command = 'bash ' + (ConvertTo-ShellWord ($machineKit + '/build.sh')) + ' ' + (ConvertTo-ShellWord $image)
Write-Host "Building $image on $Machine..."
$buildOutput = & $podman machine ssh $Machine $command
$buildStatus = $LASTEXITCODE
$marker = 'ubuntu-2404-systemd-image-id='
$builtRecords = @($buildOutput | Where-Object { $_ -cmatch '^ubuntu-2404-systemd-image-id=sha256:[0-9a-f]{64}$' })
if ($buildStatus -ne 0 -or $builtRecords.Count -ne 1) {
    if ($buildOutput) {
        Write-Host ($buildOutput -join [Environment]::NewLine)
    }
    throw "The build in Podman Machine $Machine did not return a full image ID. Check the build output and snapshot access."
}
$imageId = $builtRecords[0].Substring($marker.Length)

$inspected = & $podman --connection $Machine image inspect --format '{{.Id}}' $imageId
if ($LASTEXITCODE -ne 0) {
    throw "Could not inspect $imageId in the rootless connection for $Machine."
}
$inspectedId = 'sha256:' + (([string]$inspected).Trim() -creplace '^sha256:', '')
if ($inspectedId -cne $imageId) {
    throw "The inspected image ID does not match the build output for $image."
}

$recipe = [ordered]@{
    schema = 2
    name = 'ubuntu-2404-systemd'
    version = $version
    default = $false
    images = @(@{ local = $imageId; name = $image })
    check = @(
        'podman', 'run', '--rm', '--network=none', '--pull=never',
        '--entrypoint', '/bin/sh', $image, '-ec',
        '. /etc/os-release && test "$ID" = ubuntu && test "$VERSION_ID" = 24.04 && test -x /sbin/init && systemctl --version'
    )
    notes = @(
        'Ubuntu 24.04 systemd target for end-to-end service tests.',
        'Start the registered image with podman run --detach --systemd=always --network=none --pull=never IMAGE.'
    )
}

[IO.Directory]::CreateDirectory($recipeDirectory) | Out-Null
$staged = Join-Path $recipeDirectory ('.ubuntu-2404-systemd-' + [Guid]::NewGuid().ToString('N') + '.tmp')
try {
    $json = $recipe | ConvertTo-Json -Depth 4
    [IO.File]::WriteAllText($staged, $json + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
    Move-Item -LiteralPath $staged -Destination $recipePath -Force
} finally {
    [IO.File]::Delete($staged)
}

Write-Output "Built $image ($imageId)."
Write-Output "Recipe: $recipePath"
$quotedRecipePath = "'" + $recipePath.Replace("'", "''") + "'"
Write-Output "codex-container --container-toolchain add $quotedRecipePath"
