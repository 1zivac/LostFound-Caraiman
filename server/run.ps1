$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath '.venv\Scripts\python.exe')) { py -m venv .venv }
& '.venv\Scripts\python.exe' -m pip install -r requirements.txt
if ($LASTEXITCODE -ne 0) { throw 'Не удалось установить backend-зависимости.' }
& '.venv\Scripts\python.exe' -m uvicorn app:app --host 0.0.0.0 --port 8080
