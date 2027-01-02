$ErrorActionPreference = 'Stop'
Set-Location "$PSScriptRoot/../build/dist"

Expand-Archive -LiteralPath Slipcrest-Windows-x86_64.zip -DestinationPath app
$game = (Resolve-Path 'app/Slipcrest/Slipcrest.exe').Path
$log = Join-Path $PWD 'verify.log'
$process = Start-Process -FilePath $game -ArgumentList @('--headless','--log-file',('"' + $log + '"'),'--quit-after','360','--','--verify') -Wait -PassThru
if (Test-Path $log) { Get-Content $log }
if ($process.ExitCode -ne 0 -or !(Test-Path $log)) { throw 'The Windows application failed to start.' }
if (!(Select-String -Path $log -SimpleMatch 'SLIPCREST READY' -Quiet) -or (Select-String -Path $log -SimpleMatch 'ERROR:' -Quiet)) {
  throw 'Windows failed the riding checks.'
}
