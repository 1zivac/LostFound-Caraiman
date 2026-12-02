# LostFound — бюро находок кампуса

Учебный проект Caraiman Maxim для PAM. Приложение помогает студентам публиковать объявления о потерянных и найденных вещах, отправлять заявки владельцам и вести переписку.

**Онлайн-демо:** https://1zivac.github.io/LostFound-Caraiman/

## Возможности

- Регистрация и вход; учебные объявления доступны в демо-режиме.
- Общая доска «Потерял / Нашёл», поиск и фильтрация.
- Просмотр, создание, редактирование и закрытие объявлений.
- Заявка владельца с описанием отличительных деталей и чат по заявке.
- Личный раздел с объявлениями и заявками; профиль.
- Android-приложение и Flutter Web-клиент.
- REST API на FastAPI, SQLite и JWT; пагинация и загрузка фотографий до 5 МБ.
- Кэширование доски и заявок на клиенте.

## Структура проекта

```text
lib/                  Flutter UI, маршруты, состояние и модели
lib/data/             mock- и HTTP-репозитории
android/              Android-проект
web/                  ресурсы Flutter Web
server/app.py         FastAPI backend и SQLite
server/test_api.py    тесты API
test/                 тесты Flutter
.github/workflows/    тестирование, сборка и публикация веб-демо
```

## Онлайн-демо

Откройте ссылку в начале README. Браузерная версия работает в демо-режиме без backend: учебные данные и изменения хранятся в локальном хранилище текущего браузера и не синхронизируются между пользователями. Для полного API предусмотрен отдельный локальный запуск ниже.

## Запуск Flutter-приложения

Требуются Flutter SDK и Dart 3.7 или новее.

```powershell
flutter pub get
flutter run
```

Сборка Android APK:

```powershell
flutter build apk --release
```

APK создаётся в `build/app/outputs/flutter-apk/app-release.apk`.

## Запуск backend

Требуется Python 3.11 или новее. В отдельном терминале:

```powershell
cd server
.\run.ps1
```

Документация API: http://localhost:8080/docs. При первом запуске backend создаёт SQLite-базу и учебные записи. Тестовый вход: `campus@demo.md` / `demo123`. Используйте этот пароль только локально для демонстрации.

Для подключения Flutter-клиента к API:

```powershell
flutter run --dart-define=API_BASE_URL=http://localhost:8080
```

Для Android-эмулятора укажите `http://10.0.2.2:8080`. Загруженные фотографии сохраняются в `server/uploads/`.

## Проверки

```powershell
flutter analyze
flutter test
```

```powershell
cd server
pip install -r requirements-dev.txt
pytest -q
```

GitHub Actions запускает тесты API и Flutter, собирает веб-версию и APK. Веб-версия публикуется в GitHub Pages при изменениях в ветке `main`.

## Этапы PAM

- **L2:** экраны Material 3 и учебная доска объявлений.
- **L3:** переходы между доской, карточкой, заявкой и чатом; проверка форм.
- **L4:** модели, Repository, mock-данные, фильтры и состояние переписки.
- **L5:** HTTP-клиент, FastAPI/SQLite, JWT, CRUD, пагинация, фото и формат ошибок.
- **L6:** offline-кэш, тесты и Android/Web release-сборка.
