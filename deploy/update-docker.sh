#!/usr/bin/env bash
# =============================================================================
# SmartOLT GPON Manager — Update Cepat dari GitHub (Docker)
# Cara pakai: sudo bash deploy/update-docker.sh
# =============================================================================
set -euo pipefail

APP_DIR="${APP_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
BRANCH="${BRANCH:-main}"

cd "${APP_DIR}"
echo "[SmartOLT Docker] Menarik update terbaru dari branch ${BRANCH}..."
git fetch origin "${BRANCH}"
git pull --ff-only origin "${BRANCH}"

echo "[SmartOLT Docker] Pastikan permission ./data untuk user node (UID 1000)..."
mkdir -p "${APP_DIR}/data"
chown -R 1000:1000 "${APP_DIR}/data"

echo "[SmartOLT Docker] Build ulang & restart container..."
docker compose up -d --build --remove-orphans

echo "[SmartOLT Docker] Membersihkan image lama yang tidak terpakai..."
docker image prune -f >/dev/null 2>&1 || true

echo "[OK] Update selesai! Cek status:"
docker compose ps
