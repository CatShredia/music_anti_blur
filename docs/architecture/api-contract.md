# Music Anti Blur — API contract

Версия: 1.1
Формат: JSON over HTTPS, UTF-8
Связанные документы: [00-ai-agents.md](../ai-agents.md), [01-product-plan.md](../domain/product.md), [02-database-overview.md](../architecture/database.md), [04-operations.md](../operations/operations.md), [05-local-setup.md](../operations/local-setup.md)

Обзор HTTP/SignalR. Определения маршрутов и DTO в коде и Swagger в Development (`/swagger`) отражают текущую реализацию; подробности ниже сверяйте с ними. Аудиобайты через API не проходят.

---

## 1. Общие соглашения

- Base path `/api/v1`; hub `/hubs/playback`.
- UUID — lowercase canonical string, время — ISO 8601 UTC, позиции/длительности — целые миллисекунды.
- Enum-коды lowercase. Auth: `Authorization: Bearer`; access TTL 15 минут.
- Retryable authenticated mutation принимает `Idempotency-Key` UUID, scoped по `(user, route)` на 24 часа. Login/refresh и другие ответы с token secrets используют собственную атомарность и не кэшируются idempotency layer. Тот же key с иным body → `409 idempotency_conflict`.
- `X-Request-Id` возвращается сервером. Клиент шлёт `X-Device-Id` (UUID) на auth и playback; без заголовка сервер генерирует новый id на запрос.
- Обычный JSON body ≤ 256 KiB.
- Успехи: `200` чтение/команда, `201` создание, `202` асинхронно принято, `204` удаление/выход.

Ошибки — `application/problem+json` RFC 9457:

`errors` — карта поле → массив **машинных кодов** (клиент переводит их на язык UI):

```json
{
  "type": "https://music-anti-blur/errors/validation-failed",
  "title": "Validation failed",
  "status": 400,
  "code": "validation_failed",
  "requestId": "uuid",
  "errors": {
    "login": ["login_format"],
    "password": ["password_length"]
  }
}
```

Поля: `login`, `email`, `identifier`, `identifierType`, `password`, `newPassword`, `currentPassword`, `code`, `preferredQuality`, `refreshToken`.

Коды в `errors`: `required`, `login_format`, `email_format`, `password_length`, `password_common`, `code_format`, `identifier_type`, `preferred_quality`, `identifier_taken`. Для неверного/истёкшего кода подтверждения: HTTP `400` `invalid_token` и `errors.code = ["invalid_token"]`.

Слои одной и той же политики: Flutter (до запроса), API (до записи), Postgres CHECK/UNIQUE (гонка и обход клиента). Unique violation → `409 identifier_taken` с полем `login` или `email`. CHECK violation → `400 validation_failed`.

| HTTP | Коды |
|---|---|
| 400 | `validation_failed`, `invalid_token` |
| 401 | `invalid_credentials`, `invalid_token` |
| 403 | `email_not_verified`, `admin_required` |
| 404 | `not_found`, включая чужой private resource |
| 409 | `identifier_taken`, `revision_conflict`, `not_writer`, `invalid_state`, `idempotency_conflict` |
| 413 | `file_too_large`, `quota_exceeded` |
| 422 | `unsupported_audio`, `duration_exceeded`, `quality_unavailable`, `source_unavailable`, `checksum_mismatch` |
| 429 | `rate_limited`, обязательно `Retry-After` |
| 503 | `dependency_unavailable`, `queue_overloaded` |

Idempotency records хранятся в PostgreSQL (`idempotency_records`). Транзакция берёт advisory lock по `(user, route, key)`, проверяет replay, выполняет DB mutation и сохраняет response до commit. Конкурент ждёт lock и возвращает committed response; durable `in_progress` нет. Потеря Redis не повторяет mutation.

---

## 2. Auth

### 2.1. Регистрация и email

`POST /auth/register`:

```json
{ "login": "user", "email": "user@example.com", "password": "..." }
```

`login` и `email` обязательны. Тип по `@` не угадывается. Email = `lower(trim)`. Пароль 12–128 Unicode-символов, не нормализуется. Успех → `201` + access/refresh (вход по login сразу). `email_verified_at` пуст, пока не пройдёт `email/verify`; вход и reset по email до verification запрещены.

- `POST /auth/email/verify { code }` → `204`, atomic consume. `code` — 6 цифр из письма.
- `POST /auth/email/resend { email }` → всегда `202`; старые registration codes инвалидируются.

В API присутствуют `POST /me/identifiers/email` и `POST /me/identifiers/email/confirm`; доступность этого сценария в клиенте следует проверять отдельно.

### 2.2. Сессии и reset

`POST /auth/login { identifierType, identifier, password }` → `{ accessToken, accessExpiresAt, refreshToken, refreshExpiresAt, user }`. Неверные identifier/password имеют одинаковые status/body/timing class. Если у аккаунта подтверждён email, после выдачи сессии в очередь ставится письмо о входе. Ответ не ждёт SMTP. `POST /auth/refresh` письмо не шлёт. Нет email или он не подтверждён — письма нет.

`POST /auth/refresh { refreshToken }` атомарно гасит текущий token и выдаёт потомка. Повтор rotated token → `401` и revoke family. Из двух конкурентных refresh успешен один.

- `POST /auth/logout` → revoke family, `204`.
- `POST /auth/logout-all` → revoke всех refresh пользователя, `204`.
- `GET /me` → `{ id, login, email, role, emailVerifiedAt, avatarUrl, avatarColor }`. `avatarColor` — hex из палитры сервера (всегда есть), `avatarUrl` — presign/CDN (TTL 1 час) или `null`. Буква аватара-заглушки — первая буква `login`, при его отсутствии `email`. Те же `avatarUrl`/`avatarColor` приходят в `user` ответов `/auth/*`.
- `PUT /me/avatar` (multipart, поле `file`) → обновлённый `user`. Тот же контроль, что у обложки: jpeg/png по сигнатуре, до 5 МБ; иначе `400` с `errors.file`. Каждая загрузка пишет новый ключ, прежний объект ставится в `object_deletions`.
- `DELETE /me/avatar` → обновлённый `user` (`avatarUrl: null`), объект ставится в `object_deletions`. Повтор безопасен.
- `GET /me/devices` → активные сессии: `[{ deviceId, lastSeenAt, current, name?, signedInAt?, ip? }]`. `current` — устройство из заголовка `X-Device-Id`. `name`, `signedInAt`, `ip` берутся из последнего успешного входа устройства в журнале входов (`null`, если запись уже удалена по retention). `name` строится из `User-Agent`: браузер → «Windows · Chrome»; нативный клиент шлёт `MusicAntiBlur/1.0 (<ОС>; <модель>)` → «HONOR X9b · Android 14».
- `DELETE /me/devices/{deviceId}` → `204`, гасит все живые refresh этого устройства и после commit шлёт SignalR `AccessRevoked` `{ "deviceId" }` в группу пользователя. Клиент с этим `deviceId` сбрасывает локальную сессию и уходит на вход. Чужой или уже погашенный id → `404`. Если клиент не подключён к хабу, access-токен доживает до своего срока; refresh уже не действует.
- `POST /auth/forgot-password { email }` → всегда одинаковый `200`; письмо только verified email.
- `POST /auth/reset-password { code, newPassword }` → одной транзакцией consume, смена password, invalidate reset codes и revoke всех refresh. Сброс пароля **не** выключает 2FA.

### 2.3. Двухфакторная защита

Если у аккаунта включён второй фактор, `POST /auth/login` после верного пароля отвечает `200`, но вместо сессии:

```json
{ "twoFactorRequired": true, "challengeId": "uuid", "methods": ["totp", "email", "recovery"], "expiresAt": "…" }
```

`methods` — доступные способы в этом порядке: `totp` (приложение), `email` (только при подтверждённой почте), `recovery` (если остались коды). Аккаунты без 2FA получают прежний ответ с сессией. Challenge живёт 5 минут в Redis; письмо о входе ставится в очередь только после второго шага.

- `POST /auth/2fa/email { challengeId }` → `202`, код на почту (6 цифр, 5 минут). `409 method_unavailable`, если `email` нет в `methods`.
- `POST /auth/2fa/verify { challengeId, method, code }` → сессия, как у login. Неверный код → `400 invalid_token`. После 5 неверных попыток challenge удаляется: эта и следующие попытки → `401 challenge_expired`, нужен новый login. TOTP: окно ±1 шаг (30 с), один и тот же шаг дважды не принимается. Резервный код одноразовый, регистр и дефис не важны.

Управление (`/me/2fa`, нужен access token):

| Запрос | Ответ |
|---|---|
| `GET /me/2fa` | `{ totp, email, recoveryCodesLeft }` |
| `POST /me/2fa/totp/setup { currentPassword }` | `{ secret, otpauthUri }`; ещё не включает TOTP, черновик живёт 10 минут |
| `POST /me/2fa/totp/confirm { code }` | включает TOTP, `{ codes: [10 резервных кодов] }` — показываются один раз. `409 totp_setup_expired`, если черновик истёк |
| `POST /me/2fa/email/enable { currentPassword }` | `200 { codes }`, если резервных кодов ещё не было, иначе `204`. `409 email_not_verified` без подтверждённой почты |
| `POST /me/2fa/email/disable { currentPassword }` | `204` |
| `POST /me/2fa/recovery-codes/regenerate { currentPassword }` | `{ codes }`, старые коды гаснут. `409 two_factor_disabled` |
| `POST /me/2fa/disable { currentPassword, code }` | `204`, выключает всё. При включённом TOTP `code` — TOTP или резервный код |

Неверный `currentPassword` → `401 invalid_credentials`. Потеряны все факторы — 2FA выключает администратор вручную (удалить строки `user_two_factor` и `user_recovery_codes` пользователя).

### 2.4. Журнал входов

- `GET /me/login-events?cursor&limit` → `{ items: [{ id, at, ip, userAgent, result, method, deviceId, currentDevice, notMeAt }], nextCursor }`, новые первыми. `result`: `success`, `bad_password`, `2fa_required`, `2fa_failed`, `refresh_reuse`. `method`: `password`, `totp`, `email`, `recovery`, `refresh`. Неудачный пароль пишется, только если пользователь найден. Хранение 90 дней.
- `POST /me/login-events/{id}/not-me` → `204`. Гасит refresh-сессии устройства события и шлёт `AccessRevoked` (как `DELETE /me/devices/{id}`), отмечает `notMeAt`, отправляет письмо с советом сменить пароль. Повтор — тоже `204`.

Письмо о входе содержит время, IP, устройство (по `User-Agent`) и способ входа.

---

## 3. Каталог и поиск

- `GET /artists`, `GET /artists/{id}` — страница исполнителя: дискография, `popular` (до 5 треков) и `genres` (жанры его альбомов)
- `GET /artists/{id}/popular?limit=10` (1..50) → `{ items: [track] }`. Порядок: сумма прослушиваний всех пользователей по убыванию, при равенстве выше трек, который текущий пользователь слушал чаще, затем порядок в альбоме. Числа прослушиваний в ответе нет; без прослушиваний список пуст. Удалённые (мягко) треки не попадают.
- `GET /genres` → `[{ id, name, albumCount, trackCount }]` по алфавиту; `GET /genres/{id}` → `{ id, name, albums[], popularTracks[] }` (до 50 альбомов и 20 популярных треков жанра; трек принадлежит жанру, если жанр стоит у него самого или у его альбома)
- `GET /albums?artistId=`, `GET /albums/{id}`
- `GET /tracks/{id}` → включает `liked: bool` для текущего пользователя
- `GET /search?q=&cursor=&limit=20` — одна выдача по типам `artist`, `album`, `track`, `genre`; фильтра по типу нет
- `GET /albums/{id}` и `GET /tracks/{id}` содержат `genres: [{ id, name }]`

Альбом (list/detail) и альбомы в `GET /artists/{id}` отдают `coverObjectKey` (ключ в бакете) и, если ключ есть, `coverUrl` + `coverUrlExpiresAt` (presign/CDN, TTL 1 час, host как у playback). `GET /tracks/{id}` повторяет `coverObjectKey` / `coverUrl` / `coverUrlExpiresAt` с альбома. Поиск обложку не включает.

Лайки и плейлист «Мне нравится»:

- `PUT /tracks/{trackId}/like` → `{ liked: true }`; добавляет трек в `liked_tracks` и в системный плейлист kind=`liked`
- `DELETE /tracks/{trackId}/like` → `204`
- `GET /tracks/{trackId}/like` → `{ liked: bool }`
- `GET /me/playlists` → список своих плейлистов (liked всегда первый), поле `isPublic`
- `GET /me/playlists/liked?cursor=&limit=` → детали «Мне нравится» + треки (новые сверху)

Пользовательские плейлисты (`kind = user`):

- `POST /me/playlists` `{ title, description?, isPublic? }` → `201`. `title` 1..200, `description` до 500; лимит `Library__MaxPlaylists` (100) → `409 limit_reached`.
- `PUT /me/playlists/{id}` `{ title?, description?, isPublic? }` (пустое `description` очищает). `DELETE /me/playlists/{id}` → `204`. Для liked обе операции и правка состава → `409 system_playlist`.
- `GET /me/playlists/{id}?cursor=&limit=` → свой плейлист (liked тоже): метаданные, `trackCount`, `coverUrls` (до 4 обложек для коллажа), треки по `position`. `GET /playlists/{id}` → то же для чужого публичного (`isOwner=false`, `ownerName`, `ownerAvatarUrl`, `ownerAvatarColor`, `inLibrary`); приватный, чужой и несуществующий — одинаковый `404`.
- `POST /me/playlists/{id}/tracks` `{ trackIds[], position? }` → `{ added, trackCount }`. Повторное добавление идемпотентно (`added` без дублей), `position` вставляет в позицию, лимит `Library__MaxTracksPerPlaylist` (1000) → `409 limit_reached`, неизвестный/удалённый трек → `404`.
- `DELETE /me/playlists/{id}/tracks/{trackId}` → `204`.
- `PUT /me/playlists/{id}/tracks/order` `{ trackIds[] }` — полный порядок видимых треков; набор не совпал с текущим (кто-то изменил плейлист) → `409 order_mismatch`, клиент перечитывает.
- Трек плейлиста: `addedAt` (для совместимости дублируется как `likedAt`).

Библиотека пользователя (`/me/library`):

- `GET /me/library?type=all|playlists|albums&cursor=&limit=` → плитки `{ type: playlist|album, id, title, subtitle, kind: liked|user|saved|album, isOwn, ownerName, trackCount, coverUrls[], sortAt, ownerAvatarUrl, ownerAvatarColor }`. Первым всегда liked, затем по убыванию даты (`updatedAt` для своих, `addedAt` для сохранённого). Чужие плейлисты, ставшие приватными или удалённые, не попадают в ответ. `cursor` — смещение в упорядоченном списке.
- `PUT|DELETE /me/library/playlists/{id}` — сохранить/убрать чужой публичный плейлист (ссылка, не копия). Приватный или несуществующий → `404`, свой → `409 own_playlist`. Операции идемпотентны.
- `PUT|DELETE /me/library/albums/{id}`, `GET /me/library/albums/{id}` → `{ inLibrary }`.

Ссылки:

- Deep link `musicantiblur://app/{track|album|playlist}/{id}`.
- `GET /s/{track|album|playlist}/{id}` (без авторизации) → HTML с Open Graph (название, подзаголовок, обложка) и кнопкой «Открыть в приложении». Базовый адрес ссылок — `Sharing__PublicBaseUrl` (пусто — адрес запроса). Приватный плейлист, удалённый и несуществующий трек — `404` без раскрытия названия. Обложка в превью — подписанный URL на 1 час.

`limit` 1..50; cursor opaque. Search `q` 2..100 символов, wildcard экранируются. Результаты track/album/artist/genre сортируются по rank DESC, display name, id:

```json
{ "items": [{ "type": "track", "id": "uuid", "title": "...", "subtitle": "...", "rank": 0.87 }], "nextCursor": null }
```

Жанр в выдаче: `type=genre`, `subtitle` — «Жанр». Его `rank` умножается на `Catalog__GenreRankFactor` (0.8), поэтому при равной похожести жанр идёт после артистов, альбомов и треков.

История поиска (на сервере, до `Library__SearchHistoryMax` = 50 записей на пользователя):

- `GET /me/search-history?limit=` → `[{ id, query, searchedAt }]`, новые сверху (по умолчанию 20, максимум 50).
- `POST /me/search-history` `{ query }` (2..100 символов, как у `q`) → запись. Повтор того же текста (без учёта регистра и лишних пробелов) поднимает запись наверх без дубля; записи сверх лимита вытесняются, старые первыми. Клиент пишет в историю после поиска с результатами и при выборе результата, а не на каждый символ.
- `DELETE /me/search-history/{id}` → `204` (чужая запись и несуществующая — `404`), `DELETE /me/search-history` → `204` (очистить всё).

Private metadata не включается.

Admin metadata (роль `admin`, использует seed/upload-скрипты):

- `POST /admin/artists`, `PUT /admin/artists/{id}`
- `POST /admin/albums`, `PUT /admin/albums/{id}`
- `PUT /admin/albums/{id}/cover` — multipart поле `file` (JPEG/PNG, до 5 МБ). Пишет `catalog/covers/{albumId}`, ставит `coverObjectKey`. `400` `cover_type` / `file_too_large`; `404` нет альбома.
- `POST /admin/tracks`, `PUT /admin/tracks/{id}`
- `GET /admin/albums/{id}/tracks` — треки альбома со сводкой рендиций: `status` (`none` | `processing` | `ready` | `failed` по последней не отменённой загрузке), `readyRenditions`, `totalRenditions`.
- `DELETE /admin/tracks/{id}` → `204`. Мягкое удаление (`deleted_at`): трек исчезает из каталога, поиска, лайков, плейлистов и playback-url. Хранится `Catalog__DeletedRetentionDays` (по умолчанию 180 дней), затем задача `purge-deleted-tracks` удаляет запись и ставит файлы в очередь удаления S3.
- Жанры (справочник): `GET /admin/genres`, `POST /admin/genres` `{ name }` (`201`, дубль без учёта регистра — `409 genre_exists`, имя 1..60), `PUT /admin/genres/{id}` (переименование, тот же `409`), `DELETE /admin/genres/{id}` → `{ tracks, albums }` (сколько связей снято; связи удаляются каскадом).
- `PUT /admin/albums/{id}/genres` и `PUT /admin/tracks/{id}/genres` `{ genreIds[] }` — полный набор, до 10 (`400`), неизвестный жанр — `404`.
- `GET /admin/search?q=&cursor=&limit=` — как `/search`, но треки из корзины тоже в выдаче с `deleted: true`.
- Жанр из тега файла: при транскоде каталога ffprobe читает тег `genre` (разделители `;` `/` `,`), недостающие жанры создаются в справочнике и ставятся треку, если у него жанров нет, и альбому, если их нет у альбома. Ручной выбор не перезаписывается; ошибка разбора тега транскод не ломает (метрика `mab_genre_tag_errors`).
- `GET /admin/tracks/deleted` — корзина (до 200 записей): `id`, `title`, `trackNumber`, `artist`, `album`, `deletedAt`, `purgeAt`.
- `POST /admin/tracks/{id}/restore` → `200` с карточкой трека. `409 restore_conflict` (поля `trackNumber` / `isrc` = `taken`), если номер в альбоме или ISRC уже заняты; `404`, если трека нет в корзине.
- `DELETE /admin/albums/{id}`, `DELETE /admin/artists/{id}` → `204`. Без `?cascade=true` — `409 has_dependents`, если есть треки (для альбома считаются и удалённые, ещё не стёртые) или альбомы; в `extras` счётчики `albums` и `tracks` (живые). Пустой объект стирается сразу, файл обложки альбома уходит в очередь удаления S3.
- С `?cascade=true` живые треки уходят в корзину (общий `deletedAt`), а альбомы и исполнитель, у которых есть треки, скрываются (`deleted_at`); пустые альбомы стираются. Скрытые объекты не видны ни в каталоге, ни в поиске.
- `GET /admin/albums/deleted` — скрытые альбомы (до 200): `id`, `title`, `artist`, `trackCount` (треки, удалённые вместе с альбомом), `deletedAt`, `purgeAt`.
- `POST /admin/albums/{id}/restore` → `204`: возвращает альбом, его исполнителя и треки, удалённые вместе с ним. `409 restore_conflict`, если номер трека или ISRC уже заняты; `404`, если альбома нет в корзине. Восстановление трека из корзины тоже возвращает его скрытые альбом и исполнителя.

Админские списки, корзина, purge, статистика, пользователи и журнал (спринт 12.1). Все пути под `/api/v1/admin`, роль `admin`.

**Списки с счётчиками, фильтром и сортировкой.**

- `GET /admin/artists?q=&filter=&sort=&dir=&cursor=&limit=` → `{ items[], nextCursor }`. Элемент: `id`, `name`, `coverUrl`, `coverUrlExpiresAt`, `albumCount`, `trackCount` (живые), `createdAt`, `updatedAt`.
- `GET /admin/artists/{id}` → как публичная карточка (`id`, `name`, `coverUrl`, `coverUrlExpiresAt`, `albums[]`) плюс `albumCount`, `trackCount`, `createdAt`, `updatedAt`.
- `GET /admin/albums?artistId=&q=&filter=&sort=&dir=&cursor=&limit=` → `{ items[], nextCursor }`. Элемент: `id`, `title`, `year`, `coverUrl`, `coverUrlExpiresAt`, `artist {id, name}`, `trackCount`, `createdAt`, `updatedAt`.
- `GET /admin/albums/{id}/tracks?filter=&sort=&dir=` → массив (как раньше), у строки добавились `createdAt` и `updatedAt`. Без `sort` порядок прежний, по `trackNumber`.
- `filter`: `no_source` (у трека нет ни одной не отменённой загрузки; у альбома и исполнителя: есть такой трек), `failed` (последняя загрузка упала или у неё есть упавшая рендиция), `no_cover` (у альбома нет обложки; у исполнителя нет ни одного альбома с обложкой), `no_genre` (нет жанров; у исполнителя нет жанров ни у одного альбома). Один фильтр за раз.
- `sort`: `name` (по умолчанию; `sortName` исполнителя, название альбома и трека), `created`, `updated`. `dir`: `asc` | `desc`; по умолчанию `asc` для `name` и `desc` для дат. Неизвестные значения дают `400 validation_failed` (`filter`, `sort`, `dir` = `invalid`).
- `q` ищет подстроку в имени/названии без учёта регистра. `cursor` непрозрачный (смещение), `limit` 1..100.

**Зависимости и каскад.**

- `GET /admin/artists/{id}/dependents` и `GET /admin/albums/{id}/dependents` → `{ albumCount, trackCount }`: сколько живых объектов уйдёт в корзину при `?cascade=true` (для альбома `albumCount` всегда 0). `404`, если объекта нет.
- `POST /admin/artists/{id}/restore` → `204`: возвращает исполнителя и всё, что было удалено вместе с ним (альбомы и треки с тем же `deletedAt`). Ранее отдельно удалённые треки и альбомы остаются в корзине. `409 restore_conflict` (`isrc` = `taken`); `404`, если исполнителя нет в корзине.
- `GET /admin/artists/deleted` — корзина исполнителей (до 200): `id`, `name`, `albumCount`, `trackCount` (удалённые вместе с ним), `deletedAt`, `purgeAt`.

**Purge (необратимо).** Только для объектов из корзины, иначе `409 not_deleted`; нет объекта — `404`. Файлы исходников, рендиций и обложки ставятся в очередь `object_deletions` в той же транзакции.

- `DELETE /admin/tracks/{id}/purge`, `DELETE /admin/albums/{id}/purge` (с его треками), `DELETE /admin/artists/{id}/purge` (с альбомами и треками) → `200 { artists, albums, tracks }` — сколько строк стёрто. Скрытые альбом и исполнитель, у которых после purge трека не осталось содержимого, стираются вместе с ним.

**Статистика.** `GET /admin/stats` →

```json
{
  "attention": {
    "tracksWithoutSource": 0, "tracksFailed": 0,
    "renditionsFailed": 0, "renditionsStuck": 0,
    "albumsWithoutCover": 0, "albumsWithoutGenre": 0,
    "trashPurgeSoon": 0
  },
  "totals": { "artists": 0, "albums": 0, "tracks": 0, "trash": 0 },
  "users": { "total": 0, "active30d": 0, "withPrivateUploads": 0, "nearQuota": 0 }
}
```

`renditionsStuck` — `pending`/`processing` дольше 30 минут; `trashPurgeSoon` — объекты корзины (треки, альбомы, исполнители), которые будут стёрты в ближайшие 7 дней; `active30d` — пользователи с успешным входом за 30 дней; `nearQuota` — пользователи, занявшие 90% и более лимита по объёму или числу файлов.

**Пользователи.** `GET /admin/users?q=&cursor=&limit=` → `{ items[], nextCursor }`, сортировка по email/логину. `q` — подстрока email или логина. Элемент: `id`, `login`, `email`, `role`, `createdAt`, `lastLoginAt` (последний успешный вход или `null`), `quota {usedBytes, maxBytes, usedFiles, maxFiles}`, `quotaOverridden`, `avatarUrl`, `avatarColor`. Квота меняется через `PUT /admin/users/{userId}/quota`.

**Журнал аудита.** `GET /admin/audit?entityType=&entityId=&adminId=&cursor=&limit=` → `{ items[], nextCursor }`, от новых к старым, `limit` 1..200 (по умолчанию 50). Элемент: `id`, `at`, `adminUserId`, `adminName` (логин или email; `null`, если админ удалён), `action`, `entityType`, `entityId`, `summary`, `requestId`, `adminAvatarUrl`, `adminAvatarColor`. Пишутся все мутации админа: `artist|album|track.create|update|delete|restore|purge`, `album.cover`, `album.genres`, `track.genres`, `genre.create|rename|delete`, `upload.initiate|complete|abort`, `track.transcode`, `quota.set`. `entityType`: `artist`, `album`, `track`, `genre`, `user`.

CORS для браузерного клиента: в Development открыт loopback; в остальных режимах — только origin из `Cors__AllowedOrigins` (через запятую).

Admin catalog upload — тот же generation-aware multipart flow, что private, под `/admin/tracks/{trackId}/uploads` (см. §5).

---

## 4. Override, source и quality

- `GET /me` → `{ id, login, email, role, emailVerifiedAt }`.
- `GET /me/settings` → `{ preferredQuality }`.
- `PATCH /me/settings { preferredQuality }` → `200`; допустимы `auto|aac_128|aac_256|src`.
- `POST /me/plays { trackId }` → `204`. Счётчик прослушиваний пользователя и строка истории. Повтор того же трека в 30 с игнорируется. Лимит 60/мин.
- `GET /me/history?cursor=&limit=` → `{ items: [{ id, trackId, title, artistId, artistName, albumId, albumTitle, coverUrl, coverUrlExpiresAt, playedAt, playCount }], nextCursor }`.

Обложка артиста в `GET /artists` и `GET /artists/{id}` — signed URL альбома, который этот пользователь слушает чаще всего (сумма `play_count` по трекам альбома); если прослушиваний нет — альбом с обложкой (год DESC, название).
- `GET /tracks/{trackId}/override` — owner-scoped override + private status/qualities.
- `PUT /tracks/{trackId}/override { sourcePreference, displayName?, durationMs?, sizeBytes? }`.
- `DELETE /tracks/{trackId}/private-copy` — сохраняет local binding, `202`.
- `DELETE /tracks/{trackId}/override` — удаляет всю привязку, `202`.

`POST /tracks/{trackId}/playback-url`:

```json
{ "sourcePreference": "auto", "qualityPreference": "auto", "localAvailable": false }
```

Ответ — discriminated union. Remote:

```json
{
  "resolvedSource": "private",
  "delivery": "cdn",
  "resolvedQuality": "aac_256",
  "url": "https://cdn.example/path?secure-token=...",
  "expiresAt": "2026-09-10T12:10:00Z",
  "generationId": "uuid",
  "durationMs": 180000
}
```

Local:

```json
{
  "resolvedSource": "local",
  "delivery": "local",
  "url": null,
  "expiresAt": null,
  "generationId": null,
  "fallbackReason": null
}
```

`auto` source = Local → active Ready Private → Catalog. Для явного недоступного source используется тот же безопасный fallback и `fallbackReason`: `local_unavailable`, `private_not_ready` или `catalog_unavailable`; UI обязан показать его. Quality = `aac_256` → `aac_128`; при понижении ответ содержит `qualityFallbackFrom`. `src` только явно и после stream eligibility. В **продукте** URL — Yandex CDN secure token, не S3 SigV4 GET. Локально (`Storage__UseCdn=false`) URL — S3 presigned GET на MinIO; поле **`delivery` всё равно `cdn`** (discriminated union remote vs `local`). Host в подписи берётся из `Host` запроса к API, см. [05-local-setup.md](../operations/local-setup.md). ACL проверяется до owner-aware cache lookup. Flutter re-resolve до expiry или один раз после 401/403 и продолжает Range с сохранённой позиции.

Если Local недоступен, active Ready Private отсутствует и Catalog не имеет подходящей Ready-рендиции, endpoint возвращает `422 source_unavailable` с безопасными полями `{ localAvailable, privateReady, catalogReady }`, без bucket keys.

---

## 5. Private multipart upload

Лимиты: source ≤ 100 MiB, duration ≤ 60 минут, private quota по умолчанию 2 GiB и 500 файлов (`Storage__PrivateQuotaBytes`, `Storage__PrivateQuotaFiles`, переопределение на пользователя). Part 5–16 MiB, кроме последней; ≤ 10 000 частей.

1. `POST /tracks/{trackId}/private-uploads` + idempotency key:

```json
{ "fileName": "display-only.m4a", "sizeBytes": 73400320, "contentType": "audio/mp4", "checksumSha256": "base64-of-full-file" }
```

`201 { generationId, partSizeBytes, partCount, expiresAt }`. Initiate под user-scoped DB lock резервирует заявленный размер, поэтому конкурентные uploads не обходят квоту. Серверный key не содержит fileName. Старая active generation играет до publish новой.

2. `POST /tracks/{trackId}/private-uploads/{generationId}/parts { partNumbers }` возвращает short-lived presigned S3 PUT. Клиент сохраняет ETag; URL можно запросить повторно. Чужая generation → 404.

3. `POST /tracks/{trackId}/private-uploads/{generationId}/complete`:

```json
{ "parts": [{ "partNumber": 1, "etag": "\"...\"" }] }
```

Multipart ETag не считается SHA-256. После S3 complete сервер проверяет HEAD/size, а worker при чтении source вычисляет SHA-256 полного файла и сравнивает с ожидаемым hash из DB **до** ffprobe/transcode; ответ `202`. Несовпадение → `422 checksum_mismatch` + outbox cleanup.

- `DELETE /tracks/{trackId}/private-uploads/{generationId}` → abort/cancel, `202`.
- `GET /tracks/{trackId}/private-uploads/{generationId}` → safe status/error.

States: `initiated|uploading|uploaded|validating|processing|ready|failed|cancelled|deleting`. Notification содержит generationId; publish только через CAS своей generation.

Admin catalog использует идентичные routes/DTO под ролью `admin`:

- `POST /admin/tracks/{trackId}/uploads`;
- `POST /admin/tracks/{trackId}/uploads/{generationId}/parts`;
- `POST /admin/tracks/{trackId}/uploads/{generationId}/complete`;
- `GET|DELETE /admin/tracks/{trackId}/uploads/{generationId}`.

Ошибки state/idempotency/checksum те же; owner isolation заменяется `admin_required`, audit обязателен.

Повтор транскода (после `ffmpeg not found` / failed generation):

- `POST /admin/tracks/{trackId}/transcode { generationId? }` → `202`
- `GET /admin/tracks/{trackId}/renditions`
- `POST /tracks/{trackId}/private-uploads/{generationId}/transcode` → `202` (только владелец)

Квота считает active generation каждого трека и uploads в работе (`initiated`…`processing`). Заменённая или failed generation не учитывается, поэтому замена файла не съедает квоту дважды. Превышение → `413 quota_exceeded` с полем `quota: { usedBytes, maxBytes, usedFiles, maxFiles }`; объект в бакете не создаётся.

- `GET /me/quota` → `{ usedBytes, maxBytes, usedFiles, maxFiles }`.
- `GET /admin/users/{userId}/quota`, `PUT /admin/users/{userId}/quota { maxBytes?, maxFiles? }` (admin). `null` в поле — значение по умолчанию; пустое тело снимает переопределение.

---

## 6. Playback snapshot и SignalR

Полный snapshot:

```json
{
  "revision": 41,
  "writerSessionId": "uuid-or-null",
  "deviceId": "uuid-or-null",
  "trackId": "uuid-or-null",
  "positionMs": 12000,
  "isPlaying": true,
  "qualityCode": "auto",
  "source": "catalog",
  "queue": {
    "schemaVersion": 1,
    "repeat": "off",
    "shuffle": false,
    "currentItemId": "uuid-or-null",
    "items": [{ "itemId": "uuid", "trackId": "uuid", "sourcePreference": "auto" }]
  },
  "updatedAt": "2026-09-10T12:00:00Z"
}
```

Максимум 500 items / 256 KiB. Shuffle хранит фактический порядок. Snapshot нужен для продолжения на другом устройстве, но не даёт remote-control первого.

- `GET /playback-state` → snapshot + `revision`.
- `POST /playback-sessions { deviceId }` → server-generated `writerSessionId` + current snapshot; создание не захватывает writer.
- `POST /playback-sessions/{sessionId}/claim { expectedRevision }` вызывается только после локального действия Play и атомарно назначает writer.
- `PUT /playback-state { expectedRevision, writerSessionId, kind, state }`.

Только текущий writer отправляет `command|progress`; non-writer получает `409 not_writer` и snapshot. Claim нового устройства — явный handoff: прежняя session получает committed `PlaybackSnapshot` и прекращает publish. Отдельного endpoint для pause/seek другого устройства нет. Успех увеличивает revision. Revision conflict → `409 revision_conflict` с snapshot. `progress` содержит только `{ positionMs, currentItemId }`; `command` содержит полный state без server fields.

Инвариант: при непустой queue `trackId` равен `trackId` элемента `currentItemId`; при `currentItemId=null` — `trackId=null`, `isPlaying=false`, `positionMs=0`. Hub events: `PlaybackSnapshot` содержит **тот же полный DTO**, `RenditionReady`, `DevicePresence`, `AccessRevoked` `{ "deviceId" }`. Broadcast только после commit; stale revision игнорируется. `AccessRevoked` получает вся группа пользователя; сессию сбрасывает только устройство с этим `deviceId`. Reconnect: exponential backoff + jitter, refreshed JWT token factory, затем authoritative snapshot и новая session.

---

## 6.1. Отчёты клиента об ошибках

`POST /api/v1/client-errors` (без авторизации; токен, если есть, даёт `UserId` в логе) → `202`. Тело: `{ app: "app"|"admin", source: "flutter"|"platform"|"zone"|"widget", message, stack?, platform?, route?, requestId? }`. Пустой `message` → `400 validation_failed`. Сервер обрезает `message` до 1000 символов, `stack` до 8000, остальные поля до 200, маскирует токены (`Bearer`, `access_token=` и т. п.), неизвестные `app`/`source` пишет как `unknown`. Отчёт уходит в лог уровня Warning (категория `MusicAntiBlur.ClientErrors`) и в метрику `mab_client_errors_total{app,source}`.

Клиент (приложение и админка, [error_reporter.dart](../../src/mobile/lib/errors/error_reporter.dart)) шлёт непойманные исключения Flutter и платформы. Ожидаемые ошибки API (нет сети, 4xx) не отправляются, 5xx отправляются с `requestId`. Одинаковая ошибка уходит не чаще раза в минуту, не больше 20 отчётов за сессию. Пользователь видит тост с понятным текстом ([error_text.dart](../../src/mobile/lib/errors/error_text.dart)); для кода ошибки, неизвестного клиенту, текст выбирается по HTTP-статусу. Вместо красного экрана ошибки сборки виджета показывается заглушка «Не удалось показать этот блок».

## 7. Rate limits

| Группа | Лимит MVP |
|---|---|
| register | 30/час/IP |
| login | 10/5 мин/IP+identifier |
| verification resend, forgot | 3/час/email hash+IP |
| reset, verify | 10/15 мин/IP |
| refresh | 30/5 мин/family+IP |
| playback sessions create | 20/мин/user |
| playback URL | 60/мин/user |
| upload initiate | 10/час/user (`rl:private-import` / `rl:admin-import`) |
| part URL | 120/мин/user |
| admin import | 10/час/admin |
| SignalR connect | 20/5 мин/user+IP |
| playback progress (`kind=progress`) | 2/сек sustained, burst 10/user |
| playback claim + command | 20/10 сек/user |
| 2FA verify | 20/15 мин/IP; плюс 5 попыток на challenge |
| 2FA email code | 3/15 мин/challenge, 10/15 мин/IP |
| управление 2FA (`/me/2fa/*`) | 10/15 мин/user |
| bind email/login (`/me/identifiers/*`) | 5/час/user |
| «Это не я» | 10/час/user |
| отчёт клиента об ошибке (`/client-errors`) | 30/мин/IP |

Все отказы — `429 rate_limited` с `Retry-After` в секундах. IP берётся из соединения. `X-Forwarded-For` учитывается только от прокси из `ForwardedHeaders__KnownProxies` (через запятую); пустой список — заголовок игнорируется, подделать IP нельзя.

В **Development** лимиты initiate (`admin-import` и `private-import`) не применяются — иначе `seed-local-music` упирается в 10/час. Остальные лимиты действуют.

При отказе Redis auth/upload/admin/private URL, создание/claim writer session и `PUT /playback-state` fail closed с `503 dependency_unavailable`. `GET /playback-state` и catalog read могут работать degraded. Breaking changes контракта требуют новой API version. CI ([`.github/workflows/ci.yml`](../../.github/workflows/ci.yml)) сейчас: `dotnet build`/`test` и `flutter analyze`/`test`; **OpenAPI diff в CI нет**.
