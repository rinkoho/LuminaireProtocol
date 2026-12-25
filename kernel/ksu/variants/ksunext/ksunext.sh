#!/usr/bin/env bash

# ======================================================
# 🔑 ROOT SOLUTION — KernelSU-Next
# ======================================================
# Repo: https://github.com/KernelSU-Next/KernelSU-Next

KSU_DIR="${KERNEL_SRC}/KernelSU-Next"
PATCHER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${LUMINAIRE_PATCH_DIR}/kernel/ksu/checkpoint/mirrors.sh"

log "Integrating KernelSU-Next..."
cd "$KERNEL_SRC"
if [ "${SUSFS_ENABLED:-false}" = "true" ]; then
    log "SUSFS enabled — using pershoot/KernelSU-Next's pinned commit"
    KSUNEXT_REPO_URL="https://github.com/pershoot/KernelSU-Next.git"
    KSUNEXT_DEFAULT_BRANCH="dev-susfs"
    KSUNEXT_SETUP_REF="${KSUNEXT_SUSFS_FORK_REF:-}"
else
    KSUNEXT_REPO_URL="https://github.com/KernelSU-Next/KernelSU-Next.git"
    KSUNEXT_DEFAULT_BRANCH="dev"
    KSUNEXT_SETUP_REF="${KSUNEXT_REF:-}"
fi

rm -rf "$KSU_DIR"
if [ -n "$KSUNEXT_SETUP_REF" ]; then
    log "Fetching KernelSU-Next pinned commit ${KSUNEXT_SETUP_REF}"
    mkdir -p "$KSU_DIR"
    git -C "$KSU_DIR" init -q
    git -C "$KSU_DIR" remote add origin "$KSUNEXT_REPO_URL"
    git -C "$KSU_DIR" config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'
    run_quiet git -C "$KSU_DIR" fetch --depth=1 origin "$KSUNEXT_SETUP_REF" \
        || error "KernelSU-Next: fetch pinned commit failed!"
    git -C "$KSU_DIR" checkout -q FETCH_HEAD \
        || error "KernelSU-Next: checkout pinned commit failed!"
    run_quiet git -C "$KSU_DIR" fetch -q origin --tags || true
    git -C "$KSU_DIR" remote set-head origin "$KSUNEXT_DEFAULT_BRANCH" 2>/dev/null || true
    git -C "$KSU_DIR" fetch -q --unshallow origin 2>/dev/null \
        || git -C "$KSU_DIR" fetch -q origin 2>/dev/null || true
else
    retry 3 run_quiet git clone -q "$KSUNEXT_REPO_URL" "$KSU_DIR" \
        || error "KernelSU-Next: clone failed!"
    git -C "$KSU_DIR" remote set-head origin "$KSUNEXT_DEFAULT_BRANCH" 2>/dev/null || true
fi
[ -d "$KSU_DIR" ] || error "KernelSU-Next: KernelSU-Next dir not found after fetch!"
verify_pinned_ref "KernelSU-Next" "$KSU_DIR" "$KSUNEXT_SETUP_REF"

DRIVER_DIR="$KERNEL_SRC/drivers"
[ -d "$DRIVER_DIR" ] || error "KernelSU-Next: drivers/ directory not found!"
ln -sf "$(realpath --relative-to="$DRIVER_DIR" "$KSU_DIR/kernel")" "$DRIVER_DIR/kernelsu"
grep -q "kernelsu" "$DRIVER_DIR/Makefile" || printf "\nobj-\$(CONFIG_KSU) += kernelsu/\n" >> "$DRIVER_DIR/Makefile"
grep -q 'source "drivers/kernelsu/Kconfig"' "$DRIVER_DIR/Kconfig" || sed -i '/endmenu/i\source "drivers/kernelsu/Kconfig"' "$DRIVER_DIR/Kconfig"

cd "$ROOT_DIR"
log "KernelSU-Next integrated ✅"

log "Applying Luminaire branding..."
python3 "${PATCHER_DIR}/branding.py" "${KSU_DIR}/kernel/Kbuild" \
    || error "KernelSU-Next: branding patch failed!"
log "Branding applied ✅"

if [ "${SUSFS_ENABLED:-false}" = "true" ]; then
    KSUNEXT_CUR_BRANCH=$(git -C "$KSU_DIR" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "HEAD")
    KSUNEXT_BASE_BRANCH="${KSUNEXT_CUR_BRANCH%%-*}"
    KSUNEXT_BASE_COMMIT=$(git -C "$KSU_DIR" merge-base HEAD "refs/remotes/origin/${KSUNEXT_BASE_BRANCH}" 2>/dev/null \
        || git -C "$KSU_DIR" merge-base HEAD refs/remotes/origin/main 2>/dev/null \
        || echo HEAD)
else
    KSUNEXT_BASE_COMMIT="HEAD"
fi

KSU_LOCAL_VERSION=$(git -C "$KSU_DIR" rev-list --count "$KSUNEXT_BASE_COMMIT" 2>/dev/null || echo 0)
KSU_VERSION_CODE=$((30000 + KSU_LOCAL_VERSION))
KSU_TAG_NAME=$(git -C "$KSU_DIR" describe --tags --abbrev=0 "$KSUNEXT_BASE_COMMIT" 2>/dev/null || echo "v0.0.1")
KSU_UAPI_VERSION=$(grep -oP 'KERNEL_SU_UAPI_VERSION\s*=\s*\K[0-9]+' "${KSU_DIR}/uapi/supercall.h" 2>/dev/null || echo "")

if [ -n "$KSU_UAPI_VERSION" ]; then
    KSUNEXT_VERSION_DISPLAY="${KSU_TAG_NAME} (${KSU_VERSION_CODE}/${KSU_UAPI_VERSION})"
else
    KSUNEXT_VERSION_DISPLAY="${KSU_TAG_NAME} (${KSU_VERSION_CODE})"
fi
echo "KSUNEXT_VERSION_DISPLAY=${KSUNEXT_VERSION_DISPLAY}" >> "${GITHUB_ENV:-/dev/null}" 2>/dev/null || true
log "Version: ${KSUNEXT_VERSION_DISPLAY}"

log "Enabling KSU configs..."
if ! grep -q "^CONFIG_KSU=y" "${KERNEL_SRC}/arch/arm64/configs/gki_defconfig"; then
    cat >> "${KERNEL_SRC}/arch/arm64/configs/gki_defconfig" << 'CONFIGS'
CONFIG_KSU=y
CONFIGS
fi
log "Configs enabled ✅"

log "KernelSU-Next ready ✅"
