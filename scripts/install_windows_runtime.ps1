param(
  [Parameter(Mandatory = $true)][string]$AppRoot,
  [Parameter(Mandatory = $true)][string]$DataRoot,
  [switch]$PauseOnError
)

$ErrorActionPreference = 'Stop'
$AppRoot = [System.IO.Path]::GetFullPath($AppRoot)
$DataRoot = [System.IO.Path]::GetFullPath($DataRoot)
$logDir = Join-Path $DataRoot 'logs'
$logFile = Join-Path $logDir 'install-runtime.log'
$transcriptStarted = $false

$uv = Join-Path $AppRoot 'uv.exe'
$pythonDir = Join-Path $AppRoot 'runtime\python'
$venvDir = Join-Path $AppRoot 'venv'
$venvPython = Join-Path $venvDir 'Scripts\python.exe'
$processorDir = Join-Path $AppRoot 'processor'
$requirements = Join-Path $processorDir 'requirements.windows.txt'
$cpuRequirements = Join-Path $processorDir 'requirements.windows.cpu.txt'
$cudaRequirements = Join-Path $processorDir 'requirements.windows.cuda.txt'
$wheels = Join-Path $AppRoot 'wheels'

try {
  New-Item -ItemType Directory -Force -Path $DataRoot, $logDir | Out-Null
  Start-Transcript -Path $logFile -Append | Out-Null
  $transcriptStarted = $true

  if (-not (Test-Path -LiteralPath $uv -PathType Leaf)) {
    throw "The bundled uv runtime manager was not found: $uv"
  }

  New-Item -ItemType Directory -Force -Path $pythonDir | Out-Null
  $env:UV_PYTHON_INSTALL_DIR = $pythonDir
  $env:UV_PYTHON_PREFERENCE = 'only-managed'
  $env:UV_CACHE_DIR = Join-Path $AppRoot 'cache\uv'
  $env:PYTHONUTF8 = '1'
  $env:PYTHONIOENCODING = 'utf-8'

  Write-Host 'Installing the private Python 3.10 runtime...'
  & $uv python install 3.10 --install-dir $pythonDir
  if ($LASTEXITCODE -ne 0) { throw 'Could not install the private Python runtime.' }

  $basePython = Get-ChildItem -LiteralPath $pythonDir -Filter 'python.exe' -File -Recurse |
    Select-Object -First 1 -ExpandProperty FullName
  if (-not $basePython) {
    $findOutput = & $uv python find 3.10 --managed-python 2>&1
    Write-Host "uv python find output: $($findOutput -join ' ')"
    throw "Could not locate the private Python 3.10 runtime under $pythonDir."
  }

  if (-not (Test-Path -LiteralPath $venvPython -PathType Leaf)) {
    Write-Host 'Creating the YouChords Python environment...'
    & $uv venv --python $basePython --seed $venvDir
    if ($LASTEXITCODE -ne 0) { throw 'Could not create the YouChords Python environment.' }
  }

  Write-Host 'Installing local processing and AI packages. This first setup is large and may take a while...'
  & $uv pip install --python $venvPython 'setuptools<81' wheel 'Cython<3' 'numpy<2' 'scipy<2' mido
  if ($LASTEXITCODE -ne 0) { throw 'Could not prepare the Python build dependencies.' }

  $cudaAvailable = $false
  try {
    $nvidiaSmi = Get-Command nvidia-smi.exe -ErrorAction Stop
    & $nvidiaSmi.Source --query-gpu=name --format=csv,noheader *> $null
    $cudaAvailable = $LASTEXITCODE -eq 0
  } catch {
    $cudaAvailable = $false
  }

  if ($cudaAvailable) {
    Write-Host 'NVIDIA GPU detected. Installing the CUDA processing runtime...'
    $selectedBackendRequirements = $cudaRequirements
    $backendIndex = 'https://download.pytorch.org/whl/cu121'
  } else {
    Write-Host 'No usable NVIDIA GPU detected. Installing the CPU processing runtime...'
    $selectedBackendRequirements = $cpuRequirements
    $backendIndex = 'https://download.pytorch.org/whl/cpu'
  }
  & $uv pip install --python $venvPython --no-deps --index $backendIndex --default-index https://pypi.org/simple -r $selectedBackendRequirements
  if ($LASTEXITCODE -ne 0) { throw 'Could not install the selected CPU/GPU PyTorch packages.' }
  if ($cudaAvailable) {
    & $uv pip install --python $venvPython 'nvidia-cudnn-cu12==8.9.7.29'
    if ($LASTEXITCODE -ne 0) { throw 'Could not install the CUDA runtime libraries.' }
  }
  & $uv pip install --python $venvPython --no-build-isolation --find-links $wheels -r $requirements
  if ($LASTEXITCODE -ne 0) { throw 'Could not install the YouChords packages for the selected CPU/GPU runtime.' }

  Write-Host 'Windows local processor packages are ready.' -ForegroundColor Green
  if ($transcriptStarted) {
    Stop-Transcript | Out-Null
    $transcriptStarted = $false
  }
  exit 0
} catch {
  Write-Host ''
  Write-Host 'YouChords Windows runtime setup failed:' -ForegroundColor Red
  Write-Host $_.Exception.Message -ForegroundColor Red
  Write-Host "Full install log: $logFile" -ForegroundColor Yellow
  if ($transcriptStarted) {
    try { Stop-Transcript | Out-Null } catch {}
    $transcriptStarted = $false
  }
  try {
    Copy-Item -LiteralPath $logFile -Destination (Join-Path $DataRoot 'install-runtime.log') -Force -ErrorAction SilentlyContinue
  } catch {}
  if ($PauseOnError -and [Environment]::UserInteractive) {
    Write-Host ''
    try {
      Read-Host 'Press Enter to close this window' | Out-Null
    } catch {
      # Non-interactive stream; exit cleanly with the failure code.
    }
  }
  exit 1
} finally {
  if ($transcriptStarted) {
    try { Stop-Transcript | Out-Null } catch {}
  }
}
