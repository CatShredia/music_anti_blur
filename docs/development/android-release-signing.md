# Подпись Android release

Release-сборка использует отдельный ключ, заданный в `src/mobile/android/key.properties`; debug-ключ для неё не применяется. Оба файла — конфигурация и хранилище ключа — содержат секреты и исключены из Git.

Пример `key.properties` (значения подставляются локально):

```properties
storeFile=D:/path/to/release-key.jks
storePassword=<пароль хранилища>
keyAlias=<алиас ключа>
keyPassword=<пароль ключа>
```

`storeFile` — абсолютный путь либо путь относительно `src/mobile/android`. Сохраните резервную копию ключа и паролей в защищённом месте: для обновления опубликованного приложения понадобится тот же ключ. Не добавляйте их в репозиторий или релизные архивы.

Из `src/mobile` команда для локальной USB-демонстрации:

```powershell
flutter build apk --release --dart-define=API_BASE_URL=http://127.0.0.1:5080
```

Без `key.properties` release-сборка завершается ошибкой. Debug-сборка от release-ключа не зависит.

## GitHub Actions

Задача APK запускается при push в `develop` и `main` после проверки Flutter. Она использует секреты репозитория `MAB_ANDROID_KEYSTORE_BASE64` (base64 содержимого хранилища), `MAB_ANDROID_STORE_PASSWORD`, `MAB_ANDROID_KEY_PASSWORD` и `MAB_ANDROID_KEY_ALIAS`. Runner временно создаёт ключ и `key.properties`, проверяет подпись APK и удаляет временные файлы. Значения секретов не записываются в репозиторий или артефакты.

APK в CI предназначен для USB-демонстрации и использует `API_BASE_URL=http://127.0.0.1:5080`. Для другого адреса нужна отдельная сборка. При смене ключа сначала убедитесь, что новый ключ допустим для обновлений уже распространённого приложения.
