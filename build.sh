#!/bin/bash
set -euo pipefail

PLATFORM="${PLATFORM:-apollolake}"
DSM_VERSION="${DSM_VERSION:-7.1}"
TOOLKIT_DIR="/toolkit"
TARBALLS="${TOOLKIT_DIR}/toolkit_tarballs"
ENV_ROOT="${TOOLKIT_DIR}/build_env/ds.${PLATFORM}-${DSM_VERSION}"

BASE_URL="https://global.synologydownload.com/download/ToolChain/toolkit/${DSM_VERSION}"
BASE_TARBALL="base_env-${DSM_VERSION}.txz"
DEV_TARBALL="ds.${PLATFORM}-${DSM_VERSION}.dev.txz"

# Paths inside the extracted Synology toolkit
CROSS_PREFIX="${ENV_ROOT}/usr/bin/x86_64-unknown-linux-gnu-"
KSRC="${ENV_ROOT}/usr/local/x86_64-pc-linux-gnu/x86_64-pc-linux-gnu/sys-root/usr/lib/modules/DSM-${DSM_VERSION}/build"
ARCH="x86_64"

echo "=== Building r8152 SPK for ${PLATFORM} DSM ${DSM_VERSION} ==="

# ----- Step 1: Download and extract toolkit -----
if [ ! -f "${KSRC}/Makefile" ]; then
    echo ">>> Downloading Synology toolkit..."
    mkdir -p "${TARBALLS}" "${ENV_ROOT}"

    for tarball in "${BASE_TARBALL}" "${DEV_TARBALL}"; do
        if [ "$tarball" = "$BASE_TARBALL" ]; then
            url="${BASE_URL}/base/${tarball}"
        else
            url="${BASE_URL}/${PLATFORM}/${tarball}"
        fi

        if [ ! -f "${TARBALLS}/${tarball}" ]; then
            echo "    Downloading ${tarball}..."
            wget -q --show-progress -O "${TARBALLS}/${tarball}" "${url}"
        else
            echo "    ${tarball} already cached."
        fi
    done

    echo ">>> Extracting base environment..."
    tar -xhf "${TARBALLS}/${BASE_TARBALL}" -C "${ENV_ROOT}" --exclude='./dev/*' 2>/dev/null || true

    echo ">>> Extracting dev toolkit..."
    tar -xhf "${TARBALLS}/${DEV_TARBALL}" -C "${ENV_ROOT}" 2>/dev/null || true

    if [ ! -f "${KSRC}/Makefile" ]; then
        echo "=== ERROR: kernel headers not found at ${KSRC} ==="
        exit 1
    fi
    echo ">>> Toolkit ready."
else
    echo ">>> Toolkit already cached."
fi

echo "    KSRC=${KSRC}"
echo "    ARCH=${ARCH}"
echo "    CC=gcc (container native — same arch as target)"

# ----- Step 2: Copy source to build directory -----
echo ">>> Preparing build directory..."
BUILD_DIR="/tmp/_build_r8152"
rm -rf "${BUILD_DIR}"
mkdir -p "${BUILD_DIR}"
for f in /src/r8152/*; do
    name=$(basename "$f")
    case "$name" in
        .git|output|*.o|*.ko) continue ;;
        *) cp -a "$f" "${BUILD_DIR}/" ;;
    esac
done

# ----- Step 3: Build the kernel module -----
echo ">>> Building r8152.ko..."
cd "${BUILD_DIR}"

make clean 2>/dev/null || true
make \
    KSRC="${KSRC}" \
    CROSS_COMPILE="" \
    ARCH="${ARCH}" \
    2>&1

echo ">>> Building spk_su..."
gcc -std=c99 -o spk_su spk_su.c

ls -lh r8152.ko spk_su

# ----- Step 4: Assemble SPK -----
echo ">>> Assembling SPK..."

PKG_WORK="/tmp/_spk_work"
rm -rf "${PKG_WORK}"
mkdir -p "${PKG_WORK}/package/r8152" "${PKG_WORK}/spk/scripts" "${PKG_WORK}/spk/conf"

cp r8152.ko spk_su "${PKG_WORK}/package/r8152/"
(cd "${PKG_WORK}/package" && tar czf "${PKG_WORK}/spk/package.tgz" .)

cp scripts/* "${PKG_WORK}/spk/scripts/"
cp *.rules "${PKG_WORK}/spk/scripts/"
chmod +x "${PKG_WORK}/spk/scripts/"*

cp conf/* "${PKG_WORK}/spk/conf/"
cat > "${PKG_WORK}/spk/conf/privilege" <<'PRIV'
{
    "defaults": {
        "run-as": "package"
    }
}
PRIV

cp PACKAGE_ICON.PNG PACKAGE_ICON_256.PNG "${PKG_WORK}/spk/"

PKG_VERSION=$(grep '^version=' INFO.sh | head -1 | cut -d'"' -f2)

cat > "${PKG_WORK}/spk/INFO" <<INFOEOF
package="r8152"
version="${PKG_VERSION}"
os_min_ver="7.0-40000"
displayname="RTL8152/8153/8156/8157/8159 driver"
maintainer="bb-qq"
arch="${PLATFORM}"
description="Realtek RTL8152/8153/8156/8157/8159 Based USB ethernet driver for ${PLATFORM} platforms. [DSM7 note] If this is the first time you are installing this driver, special steps are required. See the readme for details."
install_type="package"
thirdparty="yes"
startable="yes"
ctl_stop="yes"
INFOEOF

SPK_NAME="r8152_${PLATFORM}-${PKG_VERSION}.spk"
(cd "${PKG_WORK}/spk" && tar cf "/output/${SPK_NAME}" *)

echo ""
echo "=== BUILD SUCCESSFUL ==="
ls -lh "/output/${SPK_NAME}"
echo ""
echo "Install: Upload ${SPK_NAME} via DSM Package Center -> Manual Install"
