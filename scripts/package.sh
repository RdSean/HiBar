#!/bin/bash
#
# 一键打包 HiBar：归档 → 嵌入 AgentBridge → 签名 →（可选）公证 → 生成 DMG + ZIP
#
# 用法：
#   ./scripts/package.sh                         # 默认 arm64；有「HiBar Local Signing」证书就用它签名，否则 ad-hoc
#   VERSION=1.1.0 ./scripts/package.sh           # 指定版本号（默认取最近的数字 tag）
#   ARCH=universal ./scripts/package.sh          # 同时支持 Apple 芯片和 Intel
#   CODESIGN_IDENTITY=- ./scripts/package.sh     # 强制 ad-hoc 签名
#   CODESIGN_IDENTITY="Developer ID Application: xxx (TEAMID)" \
#   NOTARY_PROFILE=hibar-notary ./scripts/package.sh                # 正式分发：签名 + 公证
#   OPEN_OUTPUT=1 ./scripts/package.sh           # 完成后在 Finder 中打开产物目录
#
# 产物：build/Export/HiBar-<版本>-<架构>.dmg / .zip

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${PROJECT_ROOT}"

PROJECT_NAME="HiBar"
SCHEME_NAME="HiBar"
BUNDLE_ID="com.1more.HiBar"
PROJECT_PATH="${PROJECT_ROOT}/${PROJECT_NAME}.xcodeproj"
BUILD_DIR="${PROJECT_ROOT}/build"
DERIVED_DATA_PATH="${BUILD_DIR}/DerivedData"
ARCHIVE_PATH="${BUILD_DIR}/${PROJECT_NAME}.xcarchive"
EXPORT_PATH="${BUILD_DIR}/Export"
APP_PATH="${EXPORT_PATH}/${PROJECT_NAME}.app"
DMG_STAGING="${BUILD_DIR}/dmg-staging"

AGENTBRIDGE_DIR="${PROJECT_ROOT}/AgentBridge"
AGENTBRIDGE_BUILD_DIR="${BUILD_DIR}/AgentBridgeBuild"
AGENTBRIDGE_HELPER_PATH="${APP_PATH}/Contents/Helpers/AgentBridge"
SWIFTPM_HOME="${BUILD_DIR}/swiftpm-home"
CLANG_MODULE_CACHE_PATH="${BUILD_DIR}/clang-module-cache"
RELEASE_ENTITLEMENTS="${SCRIPT_DIR}/HiBar-release.entitlements"

# ---------- 参数 ----------

ARCH="${ARCH:-arm64}"
case "${ARCH}" in
    arm64)     XC_ARCHS="arm64";        SWIFT_ARCH_ARGS=(--arch arm64) ;;
    x86_64)    XC_ARCHS="x86_64";       SWIFT_ARCH_ARGS=(--arch x86_64) ;;
    universal) XC_ARCHS="arm64 x86_64"; SWIFT_ARCH_ARGS=(--arch arm64 --arch x86_64) ;;
    *) echo "❌ 不支持的 ARCH=${ARCH}（可选 arm64 / x86_64 / universal）"; exit 1 ;;
esac

# 版本号：VERSION 环境变量 > 最近的数字 tag（如 1.0.1）> 1.0
VERSION="${VERSION:-$(git describe --tags --abbrev=0 --match '[0-9]*' 2>/dev/null || echo "1.0")}"
# 构建号：提交数，单调递增，方便区分同版本的多次打包
BUILD_NUMBER="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
# 文件名：HEAD 不在对应 tag 上或有未提交改动时，附带短 hash 以免和正式版混淆
FILE_VERSION="${VERSION}"
if [ "$(git describe --tags --exact-match 2>/dev/null || true)" != "${VERSION}" ] || [ -n "$(git status --porcelain 2>/dev/null)" ]; then
    FILE_VERSION="${VERSION}-$(git rev-parse --short HEAD 2>/dev/null || echo dev)"
    [ -n "$(git status --porcelain 2>/dev/null)" ] && FILE_VERSION="${FILE_VERSION}-dirty"
fi
DMG_PATH="${EXPORT_PATH}/${PROJECT_NAME}-${FILE_VERSION}-${ARCH}.dmg"
ZIP_PATH="${EXPORT_PATH}/${PROJECT_NAME}-${FILE_VERSION}-${ARCH}.zip"

SIGN_IDENTITY="${CODESIGN_IDENTITY:-}"
LOCAL_SIGNING_CERT="HiBar Local Signing"
if [ -z "${SIGN_IDENTITY}" ]; then
    # 默认优先用本机的自签名证书（重装后隐私权限不丢），没有就退回 ad-hoc
    if security find-certificate -c "${LOCAL_SIGNING_CERT}" >/dev/null 2>&1; then
        SIGN_IDENTITY="${LOCAL_SIGNING_CERT}"
    else
        SIGN_IDENTITY="-"
    fi
fi
NOTARY_PROFILE="${NOTARY_PROFILE:-}"
if [ -n "${NOTARY_PROFILE}" ] && [ "${SIGN_IDENTITY}" = "-" ]; then
    echo "❌ 公证需要 Developer ID 证书，请同时设置 CODESIGN_IDENTITY"
    exit 1
fi

echo "==> 打包 ${PROJECT_NAME} ${VERSION} (${BUILD_NUMBER}) · ${ARCH} · 签名: ${SIGN_IDENTITY}"

# ---------- 1. 归档 ----------

echo "==> 清理旧产物"
rm -rf "${BUILD_DIR}"
mkdir -p "${EXPORT_PATH}"

echo "==> 归档 ${PROJECT_NAME}.app"
# 归档阶段不签名，统一在后面签（Xcode 自动签名需要开发者账号）
xcodebuild archive \
    -project "${PROJECT_PATH}" \
    -scheme "${SCHEME_NAME}" \
    -configuration Release \
    -destination "generic/platform=macOS" \
    -archivePath "${ARCHIVE_PATH}" \
    -derivedDataPath "${DERIVED_DATA_PATH}" \
    ARCHS="${XC_ARCHS}" \
    ONLY_ACTIVE_ARCH=NO \
    MARKETING_VERSION="${VERSION}" \
    CURRENT_PROJECT_VERSION="${BUILD_NUMBER}" \
    CODE_SIGN_IDENTITY="" \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGNING_ALLOWED=NO \
    -quiet

APP_SOURCE="${ARCHIVE_PATH}/Products/Applications/${PROJECT_NAME}.app"
if [ ! -d "${APP_SOURCE}" ]; then
    echo "❌ 归档中未找到 ${PROJECT_NAME}.app"
    exit 1
fi
cp -R "${APP_SOURCE}" "${APP_PATH}"

# ---------- 2. AgentBridge helper ----------

if [ -d "${AGENTBRIDGE_DIR}" ]; then
    echo "==> 构建 AgentBridge helper (${ARCH})"
    mkdir -p "${SWIFTPM_HOME}" "${CLANG_MODULE_CACHE_PATH}"
    swiftpm() {
        env HOME="${SWIFTPM_HOME}" CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH}" SWIFTPM_ENABLE_PLUGINS=0 \
            swift build \
                --package-path "${AGENTBRIDGE_DIR}" \
                --configuration release \
                --scratch-path "${AGENTBRIDGE_BUILD_DIR}" \
                --product AgentBridge \
                "${SWIFT_ARCH_ARGS[@]}" "$@"
    }
    swiftpm
    AGENTBRIDGE_BIN_DIR="$(swiftpm --show-bin-path)"
    if [ ! -x "${AGENTBRIDGE_BIN_DIR}/AgentBridge" ]; then
        echo "❌ 未找到 AgentBridge 可执行文件"
        exit 1
    fi
    mkdir -p "$(dirname "${AGENTBRIDGE_HELPER_PATH}")"
    install -m 755 "${AGENTBRIDGE_BIN_DIR}/AgentBridge" "${AGENTBRIDGE_HELPER_PATH}"
else
    echo "⚠️  未找到 AgentBridge 目录，跳过 helper 嵌入"
fi

# ---------- 3. 签名 ----------
# 归档时关了签名，产物只有链接器的临时签名，整个 .app 处于「未签名」状态，
# 而 macOS 隐私权限（日历、自动化等）按代码签名记录，必须补一次完整签名：
#   - ad-hoc（默认 -）：每次打包签名都会变，重装后隐私权限需要重新授权；
#   - 固定证书：重装后权限保持；Developer ID + 公证：别人下载也能直接打开。
# 注意：不能用 HiBar/HiBar.entitlements，那里面开了 app-sandbox。

echo "==> 签名"
SIGN_ARGS=(--force --sign "${SIGN_IDENTITY}")
if [ -n "${NOTARY_PROFILE}" ]; then
    # 公证要求 Hardened Runtime + 时间戳；release entitlements 里放行 AppleScript（读取浏览器信息）
    SIGN_ARGS+=(--options runtime --timestamp --entitlements "${RELEASE_ENTITLEMENTS}")
fi
if [ -f "${AGENTBRIDGE_HELPER_PATH}" ]; then
    codesign "${SIGN_ARGS[@]}" --identifier "${BUNDLE_ID}.AgentBridge" "${AGENTBRIDGE_HELPER_PATH}"
fi
codesign "${SIGN_ARGS[@]}" "${APP_PATH}"
codesign --verify --deep --strict "${APP_PATH}"
echo "    架构: $(lipo -archs "${APP_PATH}/Contents/MacOS/${PROJECT_NAME}")"

# ---------- 4. DMG ----------

echo "==> 生成 DMG"
rm -rf "${DMG_STAGING}"
mkdir -p "${DMG_STAGING}"
cp -R "${APP_PATH}" "${DMG_STAGING}/"
ln -s /Applications "${DMG_STAGING}/Applications"   # 打开 DMG 后直接把 App 拖到「应用程序」
hdiutil create \
    -volname "${PROJECT_NAME} ${VERSION}" \
    -srcfolder "${DMG_STAGING}" \
    -fs HFS+ \
    -format UDZO \
    -imagekey zlib-level=9 \
    -ov \
    "${DMG_PATH}" >/dev/null
rm -rf "${DMG_STAGING}"
if [ "${SIGN_IDENTITY}" != "-" ]; then
    codesign --force --sign "${SIGN_IDENTITY}" ${NOTARY_PROFILE:+--timestamp} "${DMG_PATH}"
fi

# ---------- 5. 公证（可选） ----------

if [ -n "${NOTARY_PROFILE}" ]; then
    echo "==> 提交公证（profile: ${NOTARY_PROFILE}），通常需要几分钟"
    xcrun notarytool submit "${DMG_PATH}" --keychain-profile "${NOTARY_PROFILE}" --wait
    xcrun stapler staple "${DMG_PATH}"
    xcrun stapler staple "${APP_PATH}"
    spctl --assess --type open --context context:primary-signature -v "${DMG_PATH}" || true
fi

# ---------- 6. ZIP（备用） ----------

ditto -c -k --sequesterRsrc --keepParent "${APP_PATH}" "${ZIP_PATH}"

echo ""
echo "✅ 打包完成"
echo "   DMG: ${DMG_PATH} ($(du -h "${DMG_PATH}" | cut -f1))"
echo "   ZIP: ${ZIP_PATH}"
echo "   App: ${APP_PATH}"

if [ "${OPEN_OUTPUT:-0}" = "1" ]; then
    open "${EXPORT_PATH}"
fi
