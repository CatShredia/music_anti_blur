# Руководство для ИИ-агентов

Перед кодом, миграциями и советами по архитектуре прочитай этот файл (карта репозитория — [§3](#3-структура-репозитория)), затем документы из [§2](#2-документы-репозитория-docs). Если внутренний документ и внешняя статья расходятся — **побеждает `docs/` этого репозитория**.

Рабочий язык репозитория: русский (продукт, комменты к доменам). Идентификаторы кода, таблиц и HTTP — английский, как в [02-database-overview.md](02-database-overview.md).

---

## 1. Что это за продукт (коротко)

**Music Anti Blur** — стриминг с каталогом на сервере. Отличие: пользователь подменяет каталожный трек **своим** файлом (локально и/или приватной копией в Object Storage) и выбирает preference: `auto` | `catalog` | `local` | `private`.

MVP-клиент — только **Flutter**. API — **ASP.NET Core**. Аудиобайты API не принимает и не стримит: upload идёт presigned multipart прямо в Object Storage. В продукте playback — **Yandex CDN secure-token URL**. Локальная разработка: бакет — MinIO в Compose, `Storage__UseCdn=false`, playback URL — S3 presigned GET (тот же JSON `playback-url`). MinIO не заменяет Yandex CDN в проде.

Не выдумывай фичи из «типичного Spotify». Список вне MVP и out of scope — в [01-product-plan.md](01-product-plan.md) §5.

---

## 2. Документы репозитория (`docs/`)

Читать в этом порядке, если задача не указывает иное.

| Документ | Зачем агенту |
|---|---|
| [00-ai-agents.md](00-ai-agents.md) | Этот файл: приоритет источников, [структура репозитория §3](#3-структура-репозитория), стек, внешние паттерны |
| [01-product-plan.md](01-product-plan.md) | Скоуп MVP, стек, auth, качества, подмена, SignalR, критерии готовности |
| [02-database-overview.md](02-database-overview.md) | Целевая схема Postgres: таблицы, CHECK, индексы, каскады, ключи S3, чего не создавать |
| [03-api-contract.md](03-api-contract.md) | Нормативные HTTP/SignalR routes, DTO, ошибки, idempotency и rate limits |
| [04-operations.md](04-operations.md) | FFmpeg boundary, jobs, CDN/S3, telemetry, backup, deploy и retention |
| [05-local-setup.md](05-local-setup.md) | Локальный запуск Compose + API + Flutter |

Якоря, которые чаще всего нужны:

- Где лежит код: [§3 этого файла](#3-структура-репозитория)
- Стек и схема компонентов: [01-product-plan.md §2](01-product-plan.md)
- Ограничения разработчика (нет дизайна, нет веба, нет reco): [01-product-plan.md §3](01-product-plan.md)
- Регистрация email **или** login, reset по почте: [01-product-plan.md §4.1](01-product-plan.md)
- Качества и профили FFmpeg: [01-product-plan.md §4.4](01-product-plan.md)
- Local / private upload: [01-product-plan.md §4.5](01-product-plan.md)
- ER и DDL: [02-database-overview.md §4](02-database-overview.md) и [§16](02-database-overview.md)
- Таблицы, которых нет в MVP: [02-database-overview.md §14](02-database-overview.md)
- HTTP/SignalR: [03-api-contract.md](03-api-contract.md)
- Production-инварианты и cleanup: [04-operations.md](04-operations.md)
- Локальный запуск стека: [05-local-setup.md](05-local-setup.md)

Спринты разработки лежат в `no_commit/sprints/` (каталог в `.gitignore`). Это рабочие заметки для людей. Если `docs/` и спринт противоречат — правь код и схему по **`docs/`**, спринт не расширяет скоуп.

Ожидаемая раскладка в [01-product-plan.md §10](01-product-plan.md) совпадает с картой [§3](#3-структура-репозитория).

---

## 3. Структура репозитория

Один монолитный репозиторий: API, Flutter-клиент, compose для локалки, `docs/` как источник правды. Новый код клади в существующие папки, не заводи параллельные деревья (`backend/`, `app/`, второй API).

Локальный запуск — [05-local-setup.md](05-local-setup.md). Секреты — [.env.example](../.env.example) и [.env.local.example](../.env.local.example) (сам `.env` в git не коммитить).

```
.
├── README.md
├── docker-compose.yml          PostgreSQL 16, Redis 7, MailHog, MinIO
├── .env.example
├── .github/workflows/ci.yml    push/PR в develop: API build + Flutter analyze/test
├── docs/                       нормативные документы, см. §2
├── devops/                     start/stop, seed-local-music, upload-catalog-source; Object Storage/CDN
├── src/api/                    ASP.NET Core (.NET 10)
└── src/mobile/                 Flutter
```

| Путь | Зачем |
|---|---|
| [README.md](../README.md) | Описание продукта и ссылки |
| [05-local-setup.md](05-local-setup.md) | Compose, API, Flutter, MailHog, MinIO, CI |
| [docker-compose.yml](../docker-compose.yml) | Postgres, Redis, MailHog, MinIO |
| [.env.example](../.env.example) | Имена переменных; значения только локально |
| [.github/workflows/ci.yml](../.github/workflows/ci.yml) | CI на ветке `develop` |
| [docs/](./) | Product / schema / API / operations / local setup |
| [devops/](../devops/) | Скрипты start/stop, [seed-local-music.ps1](../devops/seed-local-music.ps1) / [seed-local-music.sh](../devops/seed-local-music.sh) (импорт `no_commit/music` после healthy API; обложка `cover.jpg`/`folder.jpg` или теги), [upload-catalog-source.ps1](../devops/upload-catalog-source.ps1); [yandex-storage-cdn.md](../devops/yandex-storage-cdn.md) — локальный MinIO и (позже) Yandex |

### 3.1. API — `src/api/`

Собирать **csproj**, не solution: [MusicAntiBlur.slnx](../src/api/MusicAntiBlur.slnx) сейчас пустой.

Точка входа: [Program.cs](../src/api/MusicAntiBlur.Api/Program.cs). Проект: [MusicAntiBlur.Api.csproj](../src/api/MusicAntiBlur.Api/MusicAntiBlur.Api.csproj).

```
src/api/MusicAntiBlur.Api/
├── Program.cs
├── Auth/           register, login, refresh, reset, JWT, GET /me, 2FA (TOTP/email/резервные коды), журнал входов
├── Catalog/        чтение каталога, поиск, admin metadata
├── Overrides/      per-user override, private multipart, transcode retry
├── Playback/       HTTP snapshot playback_states, Redis writer sessions / presence
├── Data/           DbContext, сущности, миграции EF
├── Hubs/           PlaybackHub (JWT + Redis backplane)
├── Jobs/           Hangfire: письма, ping, auth cleanup, transcode, S3 outbox
├── Mail/           SMTP (MailKit)
├── Media/          профили FFmpeg, ffprobe, process runner
├── Storage/        S3 (MinIO/Yandex), CDN/presign signer
├── Uploads/        playback-url, admin/private multipart, квоты, idempotency, object_deletions
├── Http/           problem+json, request id
├── Observability/  Serilog, метрики OpenTelemetry, /metrics, лог-контекст Hangfire
├── RateLimiting/   Redis, fail closed
└── Config/         загрузка корневого .env
```

| Задача | Файлы |
|---|---|
| HTTP auth | [AuthEndpoints.cs](../src/api/MusicAntiBlur.Api/Auth/AuthEndpoints.cs), [AuthService.cs](../src/api/MusicAntiBlur.Api/Auth/AuthService.cs) |
| Пароль / login / email | [AuthValidation.cs](../src/api/MusicAntiBlur.Api/Auth/AuthValidation.cs), [TokenHasher.cs](../src/api/MusicAntiBlur.Api/Auth/TokenHasher.cs) |
| JWT | [JwtTokenService.cs](../src/api/MusicAntiBlur.Api/Auth/JwtTokenService.cs) |
| Каталог / поиск | [CatalogEndpoints.cs](../src/api/MusicAntiBlur.Api/Catalog/CatalogEndpoints.cs), [CatalogService.cs](../src/api/MusicAntiBlur.Api/Catalog/CatalogService.cs), [CatalogValidation.cs](../src/api/MusicAntiBlur.Api/Catalog/CatalogValidation.cs), [CoverImageValidation.cs](../src/api/MusicAntiBlur.Api/Catalog/CoverImageValidation.cs), [PlaybackUrlService.cs](../src/api/MusicAntiBlur.Api/Catalog/PlaybackUrlService.cs) — обложка: `PUT /admin/albums/{id}/cover`, ключ `catalog/covers/{albumId}`, `coverUrl` в GET альбома/артиста/трека |
| Playback snapshot | [Playback/](../src/api/MusicAntiBlur.Api/Playback/) — `GET/PUT /playback-state`, sessions/claim; writer и presence в Redis; [PlayHistoryService.cs](../src/api/MusicAntiBlur.Api/Playback/PlayHistoryService.cs) — `POST /me/plays`, `GET /me/history` |
| Override / private | [Overrides/](../src/api/MusicAntiBlur.Api/Overrides/), [Uploads/PrivateUploadService.cs](../src/api/MusicAntiBlur.Api/Uploads/PrivateUploadService.cs) |
| Загрузка / S3 | [Uploads/](../src/api/MusicAntiBlur.Api/Uploads/), [CatalogUploadEndpoints.cs](../src/api/MusicAntiBlur.Api/Uploads/CatalogUploadEndpoints.cs), [Storage/](../src/api/MusicAntiBlur.Api/Storage/), [Media/](../src/api/MusicAntiBlur.Api/Media/) |
| Схема БД | [AppDbContext.cs](../src/api/MusicAntiBlur.Api/Data/AppDbContext.cs), [Data/Entities/](../src/api/MusicAntiBlur.Api/Data/Entities/), [Data/Migrations/](../src/api/MusicAntiBlur.Api/Data/Migrations/) — только EF-миграции |
| SignalR | [PlaybackHub.cs](../src/api/MusicAntiBlur.Api/Hubs/PlaybackHub.cs) |
| Письма / Hangfire | [EmailJobs.cs](../src/api/MusicAntiBlur.Api/Jobs/EmailJobs.cs) (ещё `MaintenanceJobs` + `RecurringJobSetup`), [StorageCleanupJobs.cs](../src/api/MusicAntiBlur.Api/Jobs/StorageCleanupJobs.cs), [TranscodeCatalogJob.cs](../src/api/MusicAntiBlur.Api/Jobs/TranscodeCatalogJob.cs), [TranscodePrivateJob.cs](../src/api/MusicAntiBlur.Api/Jobs/TranscodePrivateJob.cs), [SmtpEmailSender.cs](../src/api/MusicAntiBlur.Api/Mail/SmtpEmailSender.cs), [HangfireDashboardAuth.cs](../src/api/MusicAntiBlur.Api/Jobs/HangfireDashboardAuth.cs) |
| Rate limit | [RedisRateLimiter.cs](../src/api/MusicAntiBlur.Api/RateLimiting/RedisRateLimiter.cs) |
| Seed Development | [AdminSeeder.cs](../src/api/MusicAntiBlur.Api/Auth/AdminSeeder.cs), [CatalogSeeder.cs](../src/api/MusicAntiBlur.Api/Catalog/CatalogSeeder.cs) — только `IsDevelopment()`, имена каталога с префиксом `[SEED DATA]`. Аудио из `no_commit/music` сидер не трогает: это [seed-local-music.ps1](../devops/seed-local-music.ps1) после старта API. В Development лимиты `admin-import` и `private-import` не применяются. |

Сущности: `User`, `UserSettings`, `RefreshToken`, `PasswordResetToken`, `EmailVerificationToken`, `Artist`, `Album`, `Track`, `CatalogUpload`, `TrackRendition`, `UserTrackOverride`, `UserPrivateUpload`, `UserPrivateRendition`, `ObjectDeletion`, `IdempotencyRecord`, `PlaybackState`, `UserTrackStat`, `UserPlayHistory`. Новые таблицы — только если они есть в [02-database-overview.md](02-database-overview.md). `POST /me/identifiers/*` в коде есть, но [вне MVP](01-product-plan.md#52-out-of-scope): не расширять и не тащить в клиент.

### 3.2. Flutter — `src/mobile/`

Пакеты: [pubspec.yaml](../src/mobile/pubspec.yaml). Анализ: [analysis_options.yaml](../src/mobile/analysis_options.yaml). Смоук: [test/widget_test.dart](../src/mobile/test/widget_test.dart).

```
src/mobile/lib/
├── main.dart              экраны auth / settings, go_router
├── catalog/               дом, поиск, история, карточки artist/album/track
├── player/                AudioHandler, очередь, мини-плеер, SignalR snapshot, persist
├── overrides/             local binding (в т.ч. web no-op), SAF, private multipart, панель на карточке
├── theme.dart             темы Vize dark/light, Inter, VizeTokens (`context.vize`), VizeColors = значения тёмной темы
├── settings/              ThemeController (Система/Светлая/Тёмная, shared_preferences)
├── ../assets/fonts/       Inter 400/600/700 + OFL.txt
├── widgets.dart           шапка, чипы, поля, таббар, ошибки формы
├── validation/            auth + search; те же коды, что API/CHECK
└── api/api_client.dart    dio, JWT, refresh, X-Device-Id, problem+json
```

| Задача | Файл |
|---|---|
| Экраны и роуты | [main.dart](../src/mobile/lib/main.dart), [catalog/catalog_screens.dart](../src/mobile/lib/catalog/catalog_screens.dart), [player/](../src/mobile/lib/player/) |
| Подмена / private upload | [overrides/](../src/mobile/lib/overrides/) |
| Тема / токены | [theme.dart](../src/mobile/lib/theme.dart), [settings/theme_controller.dart](../src/mobile/lib/settings/theme_controller.dart) |
| Общие виджеты | [widgets.dart](../src/mobile/lib/widgets.dart) |
| HTTP + secure storage | [api_client.dart](../src/mobile/lib/api/api_client.dart) |
| Валидация полей | [auth_rules.dart](../src/mobile/lib/validation/auth_rules.dart), [catalog_rules.dart](../src/mobile/lib/validation/catalog_rules.dart) |

**Правило: цвета только через тему.** Экраны берут цвета из `Theme.of(context).colorScheme` и `context.vize` (textSecondary, surface, surfaceHighlight, stroke, accentMuted, warning, dangerBg), а не из `VizeColors` и не литералами `Color(...)`. Значения задаются только в `theme.dart`. Тема выбирается `ThemeController` (ключ `theme_mode` в `shared_preferences`, по умолчанию «Система»); переключатель есть в настройках приложения.

**Навигация клиента.** Вкладки (`StatefulShellRoute.indexedStack`, у каждой свой стек и скролл): Главная `/home`, Поиск `/search`, Медиатека `/library` (3 вкладки). Профиль `/profile` не вкладка: открывается поверх через круглую кнопку-аватар (инициалы) слева в шапке Главной, без таб-бара, с кнопкой «Назад» (`/settings` редиректит на него; группы Аккаунт, Воспроизведение, Хранилище, Оформление, «Выйти» с подтверждением; «Мне нравится» в профиле нет, он на Главной и в Медиатеке). Экраны авторизации и 2FA собираются в `AuthScaffold` (форма до 420 по центру). Детальные экраны (`/artist`, `/album`, `/track`, `/playlist`, `/genre`, `/liked`, `/history`, `/devices`, `/security`, `/login-history`) лежат в `ShellRoute` с той же рамкой `AppChrome` ([shell/app_shell.dart](../src/mobile/lib/shell/app_shell.dart)): плавающий мини-плеер над таб-баром остаётся виден, активной подсвечивается последняя вкладка. `VizeScaffold` внутри рамки не рисует свой низ (`ShellMarker`). Вне рамки: `/login`, `/register`, `/2fa`, `/player` (push на корневой навигатор, Hero обложки из мини-плеера), `/s/:type/:id` (deep link, redirect). Хлебные крошки «Исполнитель › Альбом»: [widgets/breadcrumbs.dart](../src/mobile/lib/widgets/breadcrumbs.dart). Цвет обложки для мини-плеера и фона плеера: [player/cover_color.dart](../src/mobile/lib/player/cover_color.dart) (кеш в памяти по URL, контраст с текстом >= 4.5). Вид медиатеки (список/сетка) хранится в `shared_preferences` (`library_view_grid`).

Платформенные обёртки (`android/`, `ios/`, …) — стандартный Flutter; бизнес-логику туда не класть.

### 3.3. Куда не класть

- Секреты, `.env`, `no_commit/` — не в git.
- Hangfire-таблицы и S3-байты — не в EF `DbContext`.
- `ListenEvent`, плейлисты, смена login/email — вне MVP, даже если в API торчат заготовки `/me/identifiers/*`.

---

## 4. Жёсткие правила скоупа

Делай, только если это есть в product plan / database overview:

- Flutter + ASP.NET Core + EF Core + PostgreSQL + Redis + Hangfire + SignalR + FFmpeg + Yandex Object Storage + Yandex CDN + SMTP.
- Регистрация: обязательны `login` и `email`. Вход: явный `identifierType` `email` | `login`, без угадывания по `@`.
- Валидация одних правил на трёх слоях: Flutter, API (`validation_failed` + `errors` с кодами полей), Postgres CHECK/UNIQUE.
- Verified email, одноразовая refresh rotation и атомарный reset с отзывом сессий.
- Несколько качеств (`aac_128`, `aac_256`, опционально `src`).
- Подмена + presigned multipart private upload с immutable generation, ACL только владелец (чужому 404).
- UI: Material 3 из коробки, без визуальной полировки.

Не делай «заодно», пока нет явного запроса и правки `docs/`:

- Blazor / любой браузерный клиент
- плейлисты и избранное
- рекомендации, `listen_events`, `pgvector`, отдельный ML
- OAuth Яндекса
- импорт Spotify / Яндекс Музыки / Apple Music
- микросервисы, Kubernetes, HLS/DASH
- публичный шаринг пользовательских файлов
- смена / привязка login и email в профиле после регистрации
- хранение аудиобайтов в PostgreSQL
- стриминг аудио телом HTTP-ответа API

Схему БД не «улучшать» в обход [02-database-overview.md](02-database-overview.md): не переименовывать таблицы, не менять каскады, не добавлять ENUM PostgreSQL вместо `text`+CHECK, не класть Hangfire-entity в DbContext.

Секреты (JWT, S3, SMTP, Redis) — только env / user-secrets, не в git.

---

## 5. Стек → официальная документация

Версии в коде фиксируй по [MusicAntiBlur.Api.csproj](../src/api/MusicAntiBlur.Api/MusicAntiBlur.Api.csproj) и [pubspec.yaml](../src/mobile/pubspec.yaml). Ниже — канонические источники, не блоги как истина.

### 5.1. ASP.NET Core, C#, API

| Тема | Ссылка |
|---|---|
| ASP.NET Core | https://learn.microsoft.com/aspnet/core/introduction-to-aspnet-core |
| Minimal APIs | https://learn.microsoft.com/aspnet/core/fundamentals/minimal-apis |
| OpenAPI / Swashbuckle | https://learn.microsoft.com/aspnet/core/fundamentals/minimal-apis/openapi |
| Аутентификация | https://learn.microsoft.com/aspnet/core/security/authentication/ |
| JWT Bearer | https://learn.microsoft.com/aspnet/core/security/authentication/jwt-authn |
| `PasswordHasher<T>` | https://learn.microsoft.com/dotnet/api/microsoft.aspnetcore.identity.passwordhasher-1 |
| Авторизация | https://learn.microsoft.com/aspnet/core/security/authorization/introduction |
| Rate limiting | https://learn.microsoft.com/aspnet/core/performance/rate-limit |
| Options / конфигурация | https://learn.microsoft.com/dotnet/core/extensions/options |
| Health checks | https://learn.microsoft.com/aspnet/core/host-and-deploy/health-checks |
| Docker | https://learn.microsoft.com/aspnet/core/host-and-deploy/docker/building-net-docker-images |

Паттерны (не раздувать до микросервисов; у нас **один API-процесс**):

| Тема | Ссылка |
|---|---|
| Типовые архитектуры веб-приложений | https://learn.microsoft.com/dotnet/architecture/modern-web-apps-azure/common-web-application-architectures |
| Модульный монолит vs микросервисы | https://learn.microsoft.com/dotnet/architecture/microservices/architect-microservice-container-applications/monolithic-application |
| REST-соглашения Microsoft | https://github.com/microsoft/api-guidelines/blob/vNext/azure/Guidelines.md |
| Problem Details (ошибки API) | https://www.rfc-editor.org/rfc/rfc9457.html |
| OWASP API Security | https://owasp.org/API-Security/ |

Для MVP достаточно: тонкие endpoints → сервисы приложения → EF `DbContext`. Не внедрять MediatR/CQRS/Clean Architecture «слои ради слоёв», пока нет боли.

### 5.2. EF Core + PostgreSQL + Npgsql

| Тема | Ссылка |
|---|---|
| EF Core | https://learn.microsoft.com/ef/core/ |
| Модели и Fluent API | https://learn.microsoft.com/ef/core/modeling/ |
| Миграции | https://learn.microsoft.com/ef/core/managing-schemas/migrations/ |
| Npgsql EF provider | https://www.npgsql.org/efcore/ |
| Naming (snake_case) | https://www.npgsql.org/efcore/modeling/naming.html |
| JSON / `jsonb` | https://www.npgsql.org/efcore/mapping/json.html |
| PostgreSQL 16 | https://www.postgresql.org/docs/16/index.html |
| `pg_trgm` | https://www.postgresql.org/docs/16/pgtrgm.html |
| Partial indexes | https://www.postgresql.org/docs/16/indexes-partial.html |
| Constraints | https://www.postgresql.org/docs/16/ddl-constraints.html |

Паттерн: **миграции EF — единственный способ менять схему** ([01-product-plan.md §7](01-product-plan.md)). Целевой DDL в overview — ориентир, не копипаста в обход EF.

### 5.3. Redis

| Тема | Ссылка |
|---|---|
| Redis docs | https://redis.io/docs/latest/ |
| StackExchange.Redis | https://stackexchange.github.io/StackExchange.Redis/ |
| IDistributedCache + Redis | https://learn.microsoft.com/aspnet/core/performance/caching/distributed |
| SignalR Redis backplane | https://learn.microsoft.com/aspnet/core/signalr/redis-backplane |

В Postgres не дублировать rate limit и presence. CDN URL cache key включает owner/rendition/generation; ACL проверять до lookup, TTL кэша короче подписи. При отказе Redis auth/upload/private URL и playback writer mutation fail closed по `03-api-contract.md`; GET snapshot может работать degraded.

### 5.4. SignalR

| Тема | Ссылка |
|---|---|
| Обзор хабов | https://learn.microsoft.com/aspnet/core/signalr/introduction |
| Хабы | https://learn.microsoft.com/aspnet/core/signalr/hubs |
| Auth на хабе | https://learn.microsoft.com/aspnet/core/signalr/authn-and-authz |
| Масштаб / backplane | https://learn.microsoft.com/aspnet/core/signalr/scale |
| .NET клиент | https://learn.microsoft.com/aspnet/core/signalr/dotnet-client |
| Flutter-клиент (пакет) | https://pub.dev/packages/signalr_netcore |

Паттерн: сервер **не играет аудио**. Хаб = versioned snapshot `playback_states` + broadcast после DB commit. Порядок задаёт монотонная `revision`, stale event клиент игнорирует; `updated_at` не используется для конкуренции. Не сериализовать `IHubContext` в Hangfire — job резолвит хаб через DI.

### 5.5. Hangfire

| Тема | Ссылка |
|---|---|
| Документация | https://docs.hangfire.io/en/latest/ |
| ASP.NET Core | https://docs.hangfire.io/en/latest/getting-started/aspnet-core-applications.html |
| Dashboard + auth | https://docs.hangfire.io/en/latest/configuration/using-dashboard.html |
| Storage PostgreSQL | https://github.com/hangfire-postgres/Hangfire.PostgreSql |
| Best practices | https://docs.hangfire.io/en/latest/best-practices.html |

Паттерн: transcode job всегда получает `generationId`, использует lease + CAS и пишет только generation-aware keys. `DisableConcurrentExecution` не заменяет идемпотентность. Удаление S3 — только через `object_deletions`; recovery и лимиты — в `04-operations.md`. Схема `hangfire` не в EF.

### 5.6. Object Storage upload, CDN secure token, Range

Продукт: Yandex Object Storage — S3-совместимый API, регион подписи обычно `ru-central1`, endpoint `https://storage.yandexcloud.net`. Локально тот же AWSSDK.S3 смотрит на MinIO (`http://127.0.0.1:9000`, `ForcePathStyle=true`, region `us-east-1`).

| Тема | Ссылка |
|---|---|
| Object Storage | https://yandex.cloud/ru/docs/storage/ |
| S3 API | https://yandex.cloud/ru/docs/storage/s3/ |
| Pre-signed URLs | https://yandex.cloud/ru/docs/storage/concepts/pre-signed-urls |
| Подпись запросов (SigV4) | https://yandex.cloud/ru/docs/storage/s3/signing-requests |
| Скачать по pre-signed | https://yandex.cloud/ru/docs/storage/operations/objects/link-for-download |
| Cloud CDN | https://yandex.cloud/ru/docs/cdn/ |
| CDN + bucket origin | https://yandex.cloud/ru/docs/cdn/quickstart/bucket |
| CDN secure tokens | https://yandex.cloud/ru/docs/cdn/concepts/secure-tokens |
| AWS SDK for .NET, S3 | https://docs.aws.amazon.com/sdk-for-net/v3/developer-guide/s3-apis-intro.html |
| MinIO (локальный S3) | https://min.io/docs/minio/container/index.html |
| HTTP Range | https://httpwg.org/specs/rfc9110.html#range.requests |

Паттерн:

- Бакет и origin приватные.
- Upload: S3 SigV4 presigned multipart PUT, API bytes не проксирует.
- Playback в продукте: **CDN secure token**, не S3 pre-signed GET с заменой hostname. Локально (`Storage__UseCdn=false`): S3 presigned GET на MinIO; поле `delivery` остаётся `cdn` (ветка remote HTTP URL), JSON тот же.
- Ответ discriminated по `delivery`: для CDN — `{ url, expiresAt, resolvedSource, resolvedQuality, generationId }`, для local — `url/expiresAt/generationId = null`. Плеер делает Range GET и re-resolve после expiry/первого 401/403.
- Ключи включают immutable `generations/{generationId}`; original filename в key не использовать.

### 5.7. FFmpeg

| Тема | Ссылка |
|---|---|
| Документация | https://ffmpeg.org/documentation.html |
| CLI | https://ffmpeg.org/ffmpeg.html |
| ffprobe | https://ffmpeg.org/ffprobe.html |
| AAC | https://trac.ffmpeg.org/wiki/Encode/AAC |

Профили продукта: `aac_128`, `aac_256` (см. план). Не включать HLS. Не запускать транскод в HTTP-request; только Hangfire. Вход недоверенный: HEAD/size, full-file SHA-256 при чтении, ffprobe, allowlist, sandbox, timeout и resource limits из `04-operations.md`.

### 5.8. Почта

| Тема | Ссылка |
|---|---|
| MailKit | https://github.com/jstedfast/MailKit |
| MailHog (локалка) | https://github.com/mailhog/MailHog |
| smtp4dev | https://github.com/rnwood/smtp4dev |

Паттерн: `forgot-password` всегда 200. Токен в БД только хеш. Письмо простое текстовое. Токены и пароли не логировать.

### 5.9. Flutter (единственный клиент MVP)

| Тема | Ссылка |
|---|---|
| Flutter | https://docs.flutter.dev/ |
| Material 3 | https://docs.flutter.dev/ui/design/material |
| Навигация | https://docs.flutter.dev/ui/navigation |
| iOS background audio | https://docs.flutter.dev/platform-integration/ios/background |
| Android background | https://docs.flutter.dev/platform-integration/android/background |
| `just_audio` | https://pub.dev/packages/just_audio |
| `audio_service` | https://pub.dev/packages/audio_service |
| Tutorial audio_service | https://github.com/ryanheise/audio_service/wiki/Tutorial |
| `audio_session` | https://pub.dev/packages/audio_session |
| `dio` | https://pub.dev/packages/dio |
| `flutter_secure_storage` | https://pub.dev/packages/flutter_secure_storage |
| `file_picker` | https://pub.dev/packages/file_picker |
| `go_router` | https://pub.dev/packages/go_router |
| Android SAF | https://developer.android.com/training/data-storage/shared/documents-files |
| iOS security-scoped bookmarks | https://developer.apple.com/documentation/foundation/url/1779698-startaccessingsecurityscopedreso |

Паттерн плеера: один `AudioHandler`. Queue item имеет `itemId` + `trackId`, snapshot — `currentItemId` + `revision`. URL резолвить в момент play и обновлять по expiry. Позиции в API/DB — **миллисекунды**; при смене файла clamp к duration. Локальный URI в API не отправлять.

### 5.10. Auth, пароли, JWT (безопасность)

| Тема | Ссылка |
|---|---|
| JWT (RFC 7519) | https://datatracker.ietf.org/doc/html/rfc7519 |
| OWASP Password Storage | https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html |
| OWASP Authentication | https://cheatsheetseries.owasp.org/cheatsheets/Authentication_Cheat_Sheet.html |
| OWASP Forgot Password | https://cheatsheetseries.owasp.org/cheatsheets/Forgot_Password_Cheat_Sheet.html |

Паттерн продукта: email verification при регистрации; refresh hash с family/rotation/reuse detection; reset атомарно отзывает все sessions; одинаковое сообщение на неверный login/password. Смена login/email после регистрации — вне MVP. Полная rate-limit matrix — `03-api-contract.md`.

### 5.11. Инфра локально

| Тема | Ссылка |
|---|---|
| Docker Compose | https://docs.docker.com/compose/ |
| PostgreSQL Docker | https://hub.docker.com/_/postgres |
| Redis Docker | https://hub.docker.com/_/redis |
| MinIO | https://min.io/docs/minio/container/index.html |
| pgsty/minio (локальный образ) | https://hub.docker.com/r/pgsty/minio |
| Serilog | https://github.com/serilog/serilog-aspnetcore |
| OpenTelemetry .NET | https://opentelemetry.io/docs/languages/dotnet/ |
| Prometheus | https://prometheus.io/docs/ |
| Grafana Loki | https://grafana.com/docs/loki/latest/ |
| Grafana Alerting provisioning | https://grafana.com/docs/grafana/latest/alerting/set-up/provision-alerting-resources/file-provisioning/ |

Ожидаемый compose: Postgres 16 + Redis + MailHog + MinIO (локальный S3). API на хосте ходит в MinIO как `http://127.0.0.1:9000`, не `http://minio:9000`. FFmpeg локально — бинарники в PATH процесса API (`start` предлагает установку). Pin FFmpeg в container image — production-инвариант [04-operations.md](04-operations.md); отдельного образа API в репозитории ещё нет ([05-local-setup.md](05-local-setup.md)). Yandex — когда подключаем облако, не вместо MinIO в локальном `start`.

---

## 6. Как агенту принимать решения

1. Задача меняет скоуп продукта? Сначала [01-product-plan.md](01-product-plan.md), не «как в Spotify».
2. Задача про таблицы, индексы, FK? Только [02-database-overview.md](02-database-overview.md).
3. Задача про route/DTO/status/SignalR event? Только [03-api-contract.md](03-api-contract.md).
4. Задача про FFmpeg/CDN/jobs/deploy/backup? [04-operations.md](04-operations.md).
5. Задача про локальный запуск стека, `.env`, seed музыки, два Flutter-клиента? [05-local-setup.md](05-local-setup.md).
6. Задача про «как это принято в .NET / Flutter / S3»? Таблица [§5](#5-стек--официальная-документация), затем официальный doc.
7. Не уверен, в MVP ли фича — **не делать**. Список «вне MVP» в плане.
8. Дизайн экранов не изобретать: Material 3, стабильные имена роутов.
9. Не коммить `no_commit/` и секреты.
10. Новый файл — в папки из [§3](#3-структура-репозитория), не плодить параллельные деревья.

Когда добавляешь новую технологию в стек — сначала правка product plan, потом код, и добавь строку в [§5](#5-стек--официальная-документация) этого файла. Когда добавляешь папку или входной файл — обнови [§3](#3-структура-репозитория).

---

## 7. Карта «фича → где правда»

| Фича | Документ / код |
|---|---|
| Где лежит файл | [§3 этого файла](#3-структура-репозитория) |
| Регистрация / login type / reset | [01-product-plan.md §4.1](01-product-plan.md), таблицы `users`, `*_tokens` в overview, код [Auth/](../src/api/MusicAntiBlur.Api/Auth/) |
| Каталог, поиск | план §4.2, `artists` / `albums` / `tracks` |
| Качества, transcode | план §4.4, `track_renditions` |
| Плеер, очередь | план §4.3, `playback_states` |
| Local + private | план §4.5, upload/rendition tables, API §5 |
| SignalR | план §4.6, API §6, [PlaybackHub.cs](../src/api/MusicAntiBlur.Api/Hubs/PlaybackHub.cs) |
| HTTP errors / rate limits | [03-api-contract.md](03-api-contract.md), [Http/](../src/api/MusicAntiBlur.Api/Http/), [RedisRateLimiter.cs](../src/api/MusicAntiBlur.Api/RateLimiting/RedisRateLimiter.cs) |
| Cleanup / backup / deploy | [04-operations.md](04-operations.md); jobs: [EmailJobs.cs](../src/api/MusicAntiBlur.Api/Jobs/EmailJobs.cs), [StorageCleanupJobs.cs](../src/api/MusicAntiBlur.Api/Jobs/StorageCleanupJobs.cs) |
| Локальный запуск стека | [05-local-setup.md](05-local-setup.md) |
| Что не создавать в БД | overview §14 |
