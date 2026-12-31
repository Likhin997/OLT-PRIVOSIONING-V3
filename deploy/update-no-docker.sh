#!/usr/bin/env bash
# =============================================================================
# SmartOLT GPON Manager — Update Cepat dari GitHub (TANPA Docker)
# Cara pakai: sudo bash deploy/update-no-docker.sh
# =============================================================================
set -euo pipefail

APP_DIR="${APP_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
BRANCH="${BRANCH:-main}"
PM2_NAME="${PM2_NAME:-smartolt}"

cd "${APP_DIR}"
echo "[SmartOLT] Menarik update terbaru dari branch ${BRANCH}..."
git fetch origin "${BRANCH}"
git pull --ff-only origin "${BRANCH}"

echo "[SmartOLT] Menginstall dependency..."
if [[ -f "${APP_DIR}/package-lock.json" ]]; then
  npm ci
else
  npm install
fi

echo "[SmartOLT] Build ulang frontend..."
npm run build

echo "[SmartOLT] Restart PM2 (${PM2_NAME})..."
pm2 restart "${PM2_NAME}" --update-env
pm2 save

echo "[OK] Update selesai! Cek log dengan: pm2 logs ${PM2_NAME}"
