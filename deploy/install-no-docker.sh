#!/usr/bin/env bash
# =============================================================================
# SmartOLT GPON Manager — Auto Installer dari GitHub (TANPA Docker)
# Kompatibel: Ubuntu 20.04 / 22.04 / 24.04 & Debian 11 / 12
#
# Cara pakai (1 perintah):
#   curl -fsSL https://raw.githubusercontent.com/USERNAME/REPO/main/deploy/install-no-docker.sh | sudo bash -s -- https://github.com/USERNAME/REPO.git
#
# Atau jalankan langsung setelah clone:
#   chmod +x deploy/install-no-docker.sh
#   sudo bash deploy/install-no-docker.sh
#
# Opsi env (opsional):
#   APP_DIR=/opt/smartolt  BRANCH=main  APP_PORT=3006  BIND_HOST=127.0.0.1  DB_MODE=sqlite|postgres
# =============================================================================
set -euo pipefail

# ---- Warna output ----
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

log()  { echo -e "${BLUE}[SmartOLT]${NC} $*"; }
ok()   { echo -e "${GREEN}[OK]${NC} $*"; }
warn() { echo -e "${YELLOW}[INFO]${NC} $*"; }
fail() { echo -e "${RED}[ERROR]${NC} $*"; exit 1; }

# ---- Cek root ----
if [[ "${EUID}" -ne 0 ]]; then
  fail "Jalankan script ini dengan sudo / root: sudo bash deploy/install-no-docker.sh"
fi

# ---- Konfigurasi ----
REPO_URL="${1:-${REPO_URL:-}}"
BRANCH="${BRANCH:-main}"
APP_DIR="${APP_DIR:-/opt/smartolt}"
APP_PORT="${APP_PORT:-3006}"
BIND_HOST="${BIND_HOST:-127.0.0.1}"
DB_MODE="${DB_MODE:-}"
PM2_NAME="${PM2_NAME:-smartolt}"

# Jika dijalankan dari dalam folder repo yang sudah di-clone, gunakan folder tersebut
if [[ -z "${REPO_URL}" && -f "./package.json" && -f "./server.ts" ]]; then
  APP_DIR="$(pwd)"
  warn "Terdeteksi di dalam folder repo: ${APP_DIR}"
fi

# Minta URL GitHub secara interaktif jika belum ada
if [[ -z "${REPO_URL}" && ! -f "${APP_DIR}/package.json" ]]; then
  read -r -p "Masukkan URL Repository GitHub (contoh: https://github.com/user/smartolt.git): " REPO_URL
  [[ -z "${REPO_URL}" ]] && fail "URL repository GitHub wajib diisi."
fi

# Pilihan database interaktif jika belum diset via env
if [[ -z "${DB_MODE}" ]]; then
  echo ""
  echo "Pilih Database:"
  echo "  1) SQLite (Ringan, otomatis, tanpa install PostgreSQL) [Rekomendasi]"
  echo "  2) PostgreSQL Lokal (Auto-install & import database/init.sql)"
  read -r -p "Pilihan [1/2, default 1]: " DB_CHOICE || true
  if [[ "${DB_CHOICE:-1}" == "2" ]]; then
    DB_MODE="postgres"
  else
    DB_MODE="sqlite"
  fi
fi

# ---- 1. Install paket sistem dasar ----
log "1/7 Menginstall paket sistem (git, curl, build-essential, python3)..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y --no-install-recommends \
  git curl ca-certificates gnupg build-essential python3 openssl
ok "Paket sistem siap."

# ---- 2. Install Node.js 22 LTS ----
NEED_NODE=1
if command -v node >/dev/null 2>&1; then
  NODE_MAJOR="$(node -v | sed 's/v//' | cut -d. -f1)"
  if [[ "${NODE_MAJOR}" -ge 20 ]]; then
    NEED_NODE=0
    ok "Node.js sudah terinstall: $(node -v)"
  fi
fi

if [[ "${NEED_NODE}" -eq 1 ]]; then
  log "2/7 Menginstall Node.js 22 LTS..."
  curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
  apt-get install -y nodejs
  ok "Node.js terinstall: $(node -v)"
else
  log "2/7 Melewati install Node.js (sudah versi >= 20)."
fi

# ---- 3. Install PM2 ----
if ! command -v pm2 >/dev/null 2>&1; then
  log "3/7 Menginstall PM2 untuk menjalankan aplikasi 24/7..."
  npm install -g pm2
  ok "PM2 terinstall: $(pm2 -v)"
else
  ok "3/7 PM2 sudah terinstall: $(pm2 -v)"
fi

# ---- 4. Clone / Update Repository dari GitHub ----
if [[ -d "${APP_DIR}/.git" ]]; then
  log "4/7 Repo sudah ada di ${APP_DIR}, menarik update terbaru (${BRANCH})..."
  git -C "${APP_DIR}" fetch origin "${BRANCH}"
  git -C "${APP_DIR}" pull --ff-only origin "${BRANCH}" || warn "Pull otomatis dilewati (ada perubahan lokal)."
elif [[ -f "${APP_DIR}/package.json" ]]; then
  ok "4/7 Menggunakan source code lokal di ${APP_DIR}."
else
  log "4/7 Meng-clone repository dari ${REPO_URL} ke ${APP_DIR}..."
  mkdir -p "$(dirname "${APP_DIR}")"
  git clone --branch "${BRANCH}" "${REPO_URL}" "${APP_DIR}"
fi
cd "${APP_DIR}"
mkdir -p "${APP_DIR}/data"

# ---- 5. Setup Database & File .env ----
log "5/7 Menyiapkan database (${DB_MODE}) dan konfigurasi .env..."
ADMIN_PASS="$(openssl rand -base64 16 | tr -d '/+=')"
PG_PASS=""

if [[ "${DB_MODE}" == "postgres" ]]; then
  apt-get install -y postgresql postgresql-contrib
  systemctl enable --now postgresql
  PG_DB="smartolt_db"
  PG_USER="smartolt"
  PG_PASS="$(openssl rand -base64 24 | tr -d '/+=')"

  su - postgres -c "psql -v ON_ERROR_STOP=1" <<SQL || true
DO \$\$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = '${PG_USER}') THEN
    CREATE ROLE ${PG_USER} WITH LOGIN PASSWORD '${PG_PASS}';
  ELSE
    ALTER ROLE ${PG_USER} WITH PASSWORD '${PG_PASS}';
  END IF;
END
\$\$;
SQL
  su - postgres -c "psql -tc \"SELECT 1 FROM pg_database WHERE datname = '${PG_DB}'\"" | grep -q 1 \
    || su - postgres -c "createdb -O ${PG_USER} ${PG_DB}"

  if [[ -f "${APP_DIR}/database/init.sql" ]]; then
    PGPASSWORD="${PG_PASS}" psql -h 127.0.0.1 -U "${PG_USER}" -d "${PG_DB}" -f "${APP_DIR}/database/init.sql" >/dev/null 2>&1 \
      || warn "Beberapa statement di database/init.sql sudah ada (aman diabaikan)."
  fi
  ok "PostgreSQL lokal siap (DB: ${PG_DB}, User: ${PG_USER})."
fi

if [[ ! -f "${APP_DIR}/.env" ]]; then
  if [[ "${DB_MODE}" == "postgres" ]]; then
    cat > "${APP_DIR}/.env" <<EOF
NODE_ENV=production
PORT=${APP_PORT}
BIND_HOST=${BIND_HOST}

PG_HOST=127.0.0.1
PG_PORT=5432
PG_USER=smartolt
PG_PASSWORD=${PG_PASS}
PG_DATABASE=smartolt_db
PG_SSL=false

SQLITE_PATH=./data/smartolt_live.sqlite
ADMIN_DEFAULT_PASSWORD=${ADMIN_PASS}
EOF
  else
    cat > "${APP_DIR}/.env" <<EOF
NODE_ENV=production
PORT=${APP_PORT}
BIND_HOST=${BIND_HOST}

# Mode SQLite (ringan & otomatis tersimpan di ./data/smartolt_live.sqlite)
SQLITE_PATH=./data/smartolt_live.sqlite
ADMIN_DEFAULT_PASSWORD=${ADMIN_PASS}
EOF
  fi
  chmod 600 "${APP_DIR}/.env"
  ok "File .env berhasil dibuat."
else
  warn "File .env sudah ada, konfigurasi lama dipertahankan."
fi

# ---- 6. Install Dependency & Build Frontend ----
log "6/7 Menjalankan npm install & build produksi (vite build)..."
if [[ -f "${APP_DIR}/package-lock.json" ]]; then
  npm ci
else
  npm install
fi
npm run build
ok "Build frontend selesai di ${APP_DIR}/dist."

# ---- 7. Jalankan Aplikasi dengan PM2 ----
log "7/7 Menjalankan ${PM2_NAME} via PM2..."
if pm2 describe "${PM2_NAME}" >/dev/null 2>&1; then
  pm2 delete "${PM2_NAME}"
fi

# Gunakan npx tsx agar server.ts berjalan stabil di semua versi Node 20/22+
NODE_ENV=production pm2 start "${APP_DIR}/node_modules/.bin/tsx" \
  --name "${PM2_NAME}" \
  --cwd "${APP_DIR}" \
  -- server.ts

pm2 save
pm2 startup systemd -u root --hp /root >/dev/null 2>&1 || true

# ---- Ringkasan Instalasi ----
echo ""
echo "=================================================================="
echo -e "${GREEN} INSTALASI SMARTOLT SELESAI (TANPA DOCKER)${NC}"
echo "=================================================================="
echo " Lokasi App : ${APP_DIR}"
echo " Database   : ${DB_MODE}"
echo " Address    : http://${BIND_HOST}:${APP_PORT}"
echo " Config     : ${APP_DIR}/.env"
if [[ -n "${ADMIN_PASS}" && -f "${APP_DIR}/.env" ]] && grep -q "${ADMIN_PASS}" "${APP_DIR}/.env"; then
  echo -e " Pass Admin : ${YELLOW}${ADMIN_PASS}${NC}  (segera ganti setelah login!)"
fi
echo ""
echo " Perintah penting:"
echo "   pm2 status                      # Cek status server"
echo "   pm2 logs ${PM2_NAME}              # Lihat log real-time"
echo "   pm2 restart ${PM2_NAME}           # Restart aplikasi"
echo "   bash ${APP_DIR}/deploy/update-no-docker.sh   # Update dari GitHub"
echo ""
if [[ "${BIND_HOST}" == "127.0.0.1" ]]; then
  echo " Catatan akses publik:"
  echo "   Backend dikunci di 127.0.0.1:${APP_PORT} agar aman dari scan Shodan."
  echo "   Gunakan Nginx (lihat deploy/nginx-smartolt.conf) atau Cloudflare Tunnel"
  echo "   untuk mengakses dari domain HTTPS Anda."
  echo "   Jika ingin akses langsung IP sementara (kurang disarankan), ubah"
  echo "   BIND_HOST=0.0.0.0 di .env lalu jalankan: pm2 restart ${PM2_NAME}"
fi
echo "=================================================================="
