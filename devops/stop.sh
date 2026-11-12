#!/usr/bin/env bash
# Останавливает API, Flutter, приложение в Android-эмуляторе и Docker Compose (Postgres, Redis, MailHog, MinIO).
# --volumes | -v  — также удалить volumes Postgres и MinIO.
set -euo pipefail

# Launched as `bash ...` from PowerShell/cmd, Git Bash keeps the Windows PATH order:
# C:\Windows\System32 (WSL bash.exe) comes before /usr/bin. Tools with a
# `#!/usr/bin/env bash` shebang (flutter, dart) then hit WSL bash and fail with
# "No such file or directory". Git's POSIX directories must come first.
PATH="/usr/bin:/bin:$PATH"
export PATH

DEVOPS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$DEVOPS_ROOT/.." && pwd)"
RUN_DIR="$DEVOPS_ROOT/.run"
API_PID_FILE="$RUN_DIR/api.pid"
REMOVE_VOLUMES=0

CALLER_DIR="$(pwd)"
restore_caller_dir() { cd "$CALLER_DIR" 2>/dev/null || true; }
trap restore_caller_dir EXIT
cd "$ROOT"

info() { printf '\033[36m%s\033[0m\n' "$*"; }
warn() { printf '\033[33m%s\033[0m\n' "$*" >&2; }
err() { printf '\033[31m%s\033[0m\n' "$*" >&2; }

for arg in "${@:-}"; do
  case "$arg" in
    --volumes|-v|-Volumes) REMOVE_VOLUMES=1 ;;
    -h|--help)
      echo "Использование: bash devops/stop.sh [--volumes]"
      exit 0
      ;;
    "")
      ;;
    *)
      err "Неизвестный аргумент '$arg'."
      exit 1
      ;;
  esac
done

stop_pid_tree() {
  local pid="$1"
  local label="${2:-процесс}"
  if [[ -z "$pid" ]]; then
    return 0
  fi
  if ! kill -0 "$pid" 2>/dev/null; then
    warn "Процесс $pid ($label) уже не запущен, пропускаем."
    return 0
  fi
  info "Останавливаем $label (pid $pid)..."
  local child
  for child in $(pgrep -P "$pid" 2>/dev/null || true); do
    stop_pid_tree "$child" "$label"
  done
  kill "$pid" 2>/dev/null || true
  sleep 0.3
  if kill -0 "$pid" 2>/dev/null; then
    kill -9 "$pid" 2>/dev/null || true
  fi
}

stop_pid_file() {
  local file="$1"
  local label="$2"
  if [[ ! -f "$file" ]]; then
    return 0
  fi
  local pid
  pid="$(tr -d '[:space:]' <"$file" || true)"
  stop_pid_tree "$pid" "$label"
  rm -f "$file"
}

stop_pattern() {
  local pattern="$1"
  local label="$2"
  if ! command -v pgrep >/dev/null 2>&1; then
    return 0
  fi
  local extra
  extra="$(pgrep -f "$pattern" || true)"
  if [[ -z "$extra" ]]; then
    return 0
  fi
  local pid
  for pid in $extra; do
    stop_pid_tree "$pid" "$label"
  done
}

stop_api() {
  stop_pid_file "$API_PID_FILE" "API"
  stop_pattern "MusicAntiBlur.Api" "API"
}

stop_flutter() {
  local f
  for f in "$RUN_DIR"/flutter*.pid; do
    [[ -f "$f" ]] || continue
    stop_pid_file "$f" "Flutter"
  done
  stop_pattern "flutter-run" "Flutter"
  stop_pattern "flutter run" "Flutter"
  stop_pattern "flutter_tools.snapshot run" "Flutter"
  stop_flutter_port 8090 "веб-админка"
  stop_flutter_windows
}

# Освобождает порт, только если его держит dart/flutter.
stop_flutter_port() {
  local port="$1"
  local label="$2"
  local pids="" pid name
  if command -v lsof >/dev/null 2>&1; then
    pids="$(lsof -t -iTCP:"$port" -sTCP:LISTEN 2>/dev/null || true)"
  fi
  for pid in $pids; do
    name="$(ps -p "$pid" -o comm= 2>/dev/null || true)"
    case "$name" in
      *dart*|*flutter*) stop_pid_tree "$pid" "$label" ;;
    esac
  done
}

# Git Bash на Windows: pgrep/lsof нет, а dartvm и окна Flutter — нативные процессы.
stop_flutter_windows() {
  command -v powershell.exe >/dev/null 2>&1 || return 0
  command -v pgrep >/dev/null 2>&1 && return 0
  powershell.exe -NoProfile -Command '
    $ids = @()
    $ids += Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -and ($_.CommandLine -match "flutter(\.bat)? run" -or $_.CommandLine -match "flutter_tools\.snapshot.*\srun\s" -or $_.CommandLine -match "Music Anti Blur") -and $_.CommandLine -notmatch "MusicAntiBlur\.Api" } | ForEach-Object { [int]$_.ProcessId }
    $ids += Get-NetTCPConnection -LocalPort 8090 -State Listen -ErrorAction SilentlyContinue | Where-Object { (Get-Process -Id $_.OwningProcess -ErrorAction SilentlyContinue).ProcessName -match "^(dart|flutter)" } | ForEach-Object { [int]$_.OwningProcess }
    foreach ($id in ($ids | Select-Object -Unique)) { if ($id -ne $PID) { Write-Host "Stopping Flutter process $id"; cmd.exe /c "taskkill /PID $id /T /F >nul 2>&1" | Out-Null } }
  ' || warn "Не удалось остановить Flutter через PowerShell, продолжаем."
}

resolve_adb() {
  if command -v adb >/dev/null 2>&1; then
    command -v adb
    return 0
  fi
  local sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
  if [[ -z "$sdk" && -n "${HOME:-}" ]]; then
    sdk="$HOME/Android/Sdk"
  fi
  if [[ -n "$sdk" && -x "$sdk/platform-tools/adb" ]]; then
    printf '%s\n' "$sdk/platform-tools/adb"
    return 0
  fi
  return 1
}

stop_emulator_app() {
  local adb
  adb="$(resolve_adb || true)"
  if [[ -z "$adb" ]]; then
    warn "adb не найден, приложение в эмуляторе не останавливаем."
    return 0
  fi
  local package="com.musicantiblur.music_anti_blur"
  local line serial
  while IFS= read -r line || [[ -n "$line" ]]; do
    serial="${line%%[[:space:]]*}"
    [[ "$serial" =~ ^emulator-[0-9]+$ ]] || continue
    [[ "$line" =~ [[:space:]]device($|[[:space:]]) ]] || continue
    info "Останавливаем приложение в $serial..."
    "$adb" -s "$serial" shell am force-stop "$package" \
      || warn "Не удалось остановить приложение на $serial."
  done < <("$adb" devices 2>/dev/null || true)
}

stop_infra() {
  if ! command -v docker >/dev/null 2>&1; then
    warn "docker не найден, Compose пропускаем."
    return 0
  fi
  if ! docker info >/dev/null 2>&1; then
    warn "Docker не запущен, Compose пропускаем."
    return 0
  fi

  local args=(compose)
  if [[ -f "$ROOT/.env" ]]; then
    args+=(--env-file .env)
  fi
  args+=(down)
  if [[ "$REMOVE_VOLUMES" -eq 1 ]]; then
    args+=(--volumes)
    info "Docker Compose down --volumes (данные Postgres будут удалены)..."
  else
    info "Docker Compose down (тома сохраняются)..."
  fi
  docker "${args[@]}" || warn "docker compose down завершился с ошибкой, продолжаем."
}

echo
printf '\033[32mMusic Anti Blur — остановка\033[0m\n'
stop_api || warn "Остановка API прошла с ошибкой, продолжаем."
stop_flutter || warn "Остановка Flutter прошла с ошибкой, продолжаем."
stop_emulator_app || warn "Остановка приложения в эмуляторе прошла с ошибкой, продолжаем."
stop_infra
info "Инфраструктура выключена."
if [[ "$REMOVE_VOLUMES" -eq 0 ]]; then
  warn "Тома Postgres и MinIO на месте. Полная очистка: bash devops/stop.sh --volumes"
fi
