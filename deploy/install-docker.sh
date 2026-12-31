#!/usr/bin/env bash
# =============================================================================
# SmartOLT GPON Manager — Auto Installer dari GitHub (PAKAI Docker)
# Kompatibel: Ubuntu 20.04 / 22.04 / 24.04 & Debian 11 / 12
#
# Cara pakai (1 perintah):
#   curl -fsSL https://raw.githubusercontent.com/USERNAME/REPO/main/deploy/install-docker.sh | sudo bash -s -- https://github.com/USERNAME/REPO.git
#
# Atau jalankan langsung setelah clone:
#   chmod +x deploy/install-docker.sh
#   sudo bash deploy/install-docker.sh
# =============================================================================
set -euo pipefail

GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

log()  { echo -e "${BLUE}[SmartOLT Docker]${NC} $*"; }
ok()   { echo -e "${GREEN}[OK]${NC} $*"; }
warn() { echo -e "${YELLOW}[INFO]${NC} $*"; }
fail() { echo -e "${RED}[ERROR]${NC} $*"; exit 1; }

if [[ "${EUID}" -ne 0 ]]; then
  fail "Jalankan script ini dengan sudo / root: sudo bash deploy/install-docker.sh"
fi

REPO_URL="${1:-${REPO_URL:-}}"
BRANCH="${BRANCH:-main}"
APP_DIR="${APP_DIR:-/opt/smartolt}"
APP_PORT="${APP_PORT:-3006}"
PG_USER="${PG_USER:-likhin}"
PG_DATABASE="${PG_DATABASE:-smartolt_db}"

# Jika dijalankan di dalam folder repo lokal, gunakan folder ini
if [[ -z "${REPO_URL}" && -f "./docker-compose.yml" && -f "./Dockerfile" ]]; then
  APP_DIR="$(pwd)"
  warn "Terdeteksi di dalam folder repo: ${APP_DIR}"
fi

if [[ -z "${REPO_URL}" && ! -f "${APP_DIR}/docker-compose.yml" ]]; then
  read -r -p "Masukkan URL Repository GitHub (contoh: https://github.com/user/smartolt.git): " REPO_URL
  [[ -z "${REPO_URL}" ]] && fail "URL repository GitHub wajib diisi."
fi

# ---- 1. Install paket dasar ----
log "1/6 Menginstall paket sistem (git, curl, openssl)..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y --no-install-recommends git curl ca-certificates openssl
ok "Paket sistem siap."

# ---- 2. Install Docker & Docker Compose Plugin ----
if ! command -v docker >/dev/null 2>&1; then
  log "2/6 Menginstall Docker Engine & Compose Plugin..."
  curl -fsSL https://get.docker.com | sh
  systemctl enable --now docker
  ok "Docker terinstall: $(docker --version)"
else
  ok "2/6 Docker sudah terinstall: $(docker --version)"
fi

if ! docker compose version >/dev/null 2>&1; then
  apt-get install -y docker-compose-plugin
fi
ok "Docker Compose siap: $(docker compose version)"

# ---- 3. Clone / Update Repository dari GitHub ----
if [[ -d "${APP_DIR}/.git" ]]; then
  log "3/6 Repo sudah ada di ${APP_DIR}, menarik update terbaru (${BRANCH})..."
  git -C "${APP_DIR}" fetch origin "${BRANCH}"
  git -C "${APP_DIR}" pull --ff-only origin "${BRANCH}" || warn "Pull otomatis dilewati (ada perubahan lokal)."
elif [[ -f "${APP_DIR}/docker-compose.yml" ]]; then
  ok "3/6 Menggunakan source code lokal di ${APP_DIR}."
else
  log "3/6 Meng-clone repository dari ${REPO_URL} ke ${APP_DIR}..."
  mkdir -p "$(dirname "${APP_DIR}")"
  git clone --branch "${BRANCH}" "${REPO_URL}" "${APP_DIR}"
fi
cd "${APP_DIR}"

# ---- 4. Siapkan folder data (UID 1000 = USER node di container) & network proxy-net ----
log "4/6 Menyiapkan volume ./data dan network Docker 'proxy-net'..."
mkdir -p "${APP_DIR}/data"
chown -R 1000:1000 "${APP_DIR}/data"

if ! docker network inspect proxy-net >/dev/null 2>&1; then
  docker network create proxy-net >/dev/null
  ok "Network eksternal 'proxy-net' berhasil dibuat."
else
  ok "Network eksternal 'proxy-net' sudah tersedia."
fi

# ---- 5. Buat file .env aman (jika belum ada) ----
GENERATED_ADMIN_PASS=""
if [[ ! -f "${APP_DIR}/.env" ]]; then
  log "5/6 Membuat file .env dengan password acak yang kuat..."
  PG_PASS="$(openssl rand -base64 32 | tr -d '/+=' | cut -c1-32)"
  GENERATED_ADMIN_PASS="$(openssl rand -base64 18 | tr -d '/+=' | cut -c1-20)"
  cat > "${APP_DIR}/.env" <<EOF
NODE_ENV=production
PORT=${APP_PORT}
BIND_HOST=0.0.0.0

PG_HOST=smartolt-postgres
PG_PORT=5436
PG_USER=${PG_USER}
PG_PASSWORD=${PG_PASS}
PG_DATABASE=${PG_DATABASE}
PG_SSL=false

ADMIN_DEFAULT_PASSWORD=${GENERATED_ADMIN_PASS}
SQLITE_PATH=/app/data/smartolt_live.sqlite
EOF
  chmod 600 "${APP_DIR}/.env"
  ok "File .env berhasil dibuat."
else
  warn "5/6 File .env sudah ada, konfigurasi lama dipertahankan."
fi

# ---- 6. Build & Jalankan Stack Docker ----
log "6/6 Build image & menjalankan container PostgreSQL + SmartOLT Web..."
docker compose up -d --build

echo ""
docker compose ps
echo ""
echo "=================================================================="
echo -e "${GREEN} INSTALASI SMARTOLT DOCKER SELESAI${NC}"
echo "=================================================================="
echo " Lokasi App : ${APP_DIR}"
echo " Alamat     : http://127.0.0.1:${APP_PORT}  (aman dari scan Shodan)"
echo " Database   : PostgreSQL 16 (privat di jaringan internal Docker)"
echo " Config     : ${APP_DIR}/.env"
if [[ -n "${GENERATED_ADMIN_PASS}" ]]; then
  echo -e " Pass Admin : ${YELLOW}${GENERATED_ADMIN_PASS}${NC}  (segera ganti setelah login!)"
fi
echo ""
echo " Perintah penting:"
echo "   cd ${APP_DIR} && docker compose ps              # Cek status container"
echo "   cd ${APP_DIR} && docker compose logs -f smartolt-web  # Lihat log real-time"
echo "   bash ${APP_DIR}/deploy/update-docker.sh         # Update dari GitHub"
echo ""
echo " Akses domain HTTPS:"
echo "   Arahkan Nginx Proxy Manager (di network 'proxy-net') ke:"
echo "     Host: jetcybernet-smartolt-saas-app   Port: ${APP_PORT}"
echo "   Atau gunakan Nginx reverse proxy (lihat deploy/nginx-smartolt.conf)"
echo "   atau Cloudflare Tunnel ke http://127.0.0.1:${APP_PORT}."
echo "=================================================================="
