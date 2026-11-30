# Проверки проекта

Ниже — команды из CI ветки `develop`. Выполняйте их из корня репозитория, кроме блока Flutter. Успешный запуск ранее не подтверждён при подготовке этого документа.

## API

```powershell
dotnet restore src/api/MusicAntiBlur.Api.Tests/MusicAntiBlur.Api.Tests.csproj
dotnet build src/api/MusicAntiBlur.Api/MusicAntiBlur.Api.csproj --no-restore -c Release
dotnet test src/api/MusicAntiBlur.Api.Tests/MusicAntiBlur.Api.Tests.csproj --no-restore -c Release
```

## Flutter

В CI для анализа, тестов и сборок закреплён Flutter **3.47.7**. Используйте эту версию для воспроизведения проверок.

```powershell
cd src/mobile
flutter pub get
flutter analyze --fatal-infos
flutter test
flutter build web -t lib/main_admin.dart --output build/web_admin
```

CI собирает подписанный release APK после успешной Flutter-задачи при push. Локальная настройка и необходимые секреты CI описаны в [инструкции по подписи](android-release-signing.md).

## Миграции

CI поднимает отдельную пустую PostgreSQL и задаёт строку подключения и остальные параметры окружения. Для аналогичной проверки используйте отдельную тестовую базу, затем из корня выполните:

```powershell
dotnet tool restore
dotnet restore src/api/MusicAntiBlur.Api/MusicAntiBlur.Api.csproj
dotnet ef migrations has-pending-model-changes --project src/api/MusicAntiBlur.Api
dotnet ef database update --project src/api/MusicAntiBlur.Api
```

`database update` изменяет указанную базу. Не направляйте команду на данные, которые нельзя менять.

## Сквозная проверка

После запуска окружения вручную проверьте вход, каталог, воспроизведение и переключение источников, приватность загрузки и продолжение на втором устройстве. Ожидаемые результаты: [сценарии](../domain/use-cases.md). Для встречи используйте [чек-лист демонстрации](demo-checklist.md).
