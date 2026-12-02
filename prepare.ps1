$ErrorActionPreference = 'Stop'
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    throw 'Для подготовки мобильных платформ сначала установите Flutter SDK и добавьте flutter в PATH.'
}
flutter create . --project-name=lostfound_caraiman --platforms=android,web --org=md.utmcampus --no-pub
if ($LASTEXITCODE -ne 0) { throw 'Flutter не смог подготовить платформенные файлы.' }
flutter pub get
if ($LASTEXITCODE -ne 0) { throw 'Flutter не смог загрузить зависимости.' }
Write-Host 'Проект готов. Запустите flutter run или flutter build apk --release.'
