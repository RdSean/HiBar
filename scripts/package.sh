#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

PROJECT_NAME="HiBar"
SCHEME_NAME="HiBar"
PROJECT_PATH="${PROJECT_ROOT}/${PROJECT_NAME}.xcodeproj"
BUILD_DIR="${PROJECT_ROOT}/build"
DERIVED_DATA_PATH="${BUILD_DIR}/DerivedData"
ARCHIVE_PATH="${BUILD_DIR}/${PROJECT_NAME}.xcarchive"
EXPORT_PATH="${BUILD_DIR}/Export"
APP_PATH="${EXPORT_PATH}/${PROJECT_NAME}.app"
ZIP_PATH="${BUILD_DIR}/${PROJECT_NAME}.zip"

AGENTBRIDGE_DIR="${PROJECT_ROOT}/AgentBridge"
AGENTBRIDGE_BUILD_DIR="${BUILD_DIR}/AgentBridgeBuild"
AGENTBRIDGE_HELPER_PATH="${APP_PATH}/Contents/Helpers/AgentBridge"
SWIFTPM_HOME="${BUILD_DIR}/swiftpm-home"
CLANG_MODULE_CACHE_PATH="${BUILD_DIR}/clang-module-cache"

echo "开始打包 ${PROJECT_NAME}..."
echo "项目根目录: ${PROJECT_ROOT}"

echo "清理旧产物..."
rm -rf "${BUILD_DIR}"
mkdir -p "${EXPORT_PATH}"

echo "归档 ${PROJECT_NAME}.app..."
xcodebuild archive \
    -project "${PROJECT_PATH}" \
    -scheme "${SCHEME_NAME}" \
    -configuration Release \
    -archivePath "${ARCHIVE_PATH}" \
    -derivedDataPath "${DERIVED_DATA_PATH}" \
    CODE_SIGN_IDENTITY="" \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGNING_ALLOWED=NO \
    AD_HOC_CODE_SIGNING_ALLOWED=YES

APP_SOURCE="${ARCHIVE_PATH}/Products/Applications/${PROJECT_NAME}.app"
if [ ! -d "${APP_SOURCE}" ]; then
    echo "❌ 归档中未找到 ${PROJECT_NAME}.app"
    exit 1
fi

echo "导出 ${PROJECT_NAME}.app..."
cp -R "${APP_SOURCE}" "${APP_PATH}"

if [ -d "${AGENTBRIDGE_DIR}" ]; then
    echo "构建 AgentBridge helper..."
    mkdir -p "${SWIFTPM_HOME}" "${CLANG_MODULE_CACHE_PATH}"
    env \
        HOME="${SWIFTPM_HOME}" \
        CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH}" \
        SWIFTPM_ENABLE_PLUGINS=0 \
        swift build \
            --package-path "${AGENTBRIDGE_DIR}" \
            --configuration release \
            --scratch-path "${AGENTBRIDGE_BUILD_DIR}" \
            --product AgentBridge

    AGENTBRIDGE_BIN_DIR="$(
        env \
            HOME="${SWIFTPM_HOME}" \
            CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH}" \
            SWIFTPM_ENABLE_PLUGINS=0 \
            swift build \
                --package-path "${AGENTBRIDGE_DIR}" \
                --configuration release \
                --scratch-path "${AGENTBRIDGE_BUILD_DIR}" \
                --show-bin-path
    )"

    if [ ! -x "${AGENTBRIDGE_BIN_DIR}/AgentBridge" ]; then
        echo "❌ 未找到 AgentBridge 可执行文件"
        exit 1
    fi

    echo "嵌入 AgentBridge helper..."
    mkdir -p "$(dirname "${AGENTBRIDGE_HELPER_PATH}")"
    install -m 755 "${AGENTBRIDGE_BIN_DIR}/AgentBridge" "${AGENTBRIDGE_HELPER_PATH}"
else
    echo "⚠️  未找到 AgentBridge 目录，跳过 helper 嵌入"
fi

echo "创建 ZIP 包..."
rm -f "${ZIP_PATH}"
ditto -c -k --sequesterRsrc --keepParent "${APP_PATH}" "${ZIP_PATH}"

echo "✅ 打包成功"
echo "App: ${APP_PATH}"
echo "Zip: ${ZIP_PATH}"

if [ "${OPEN_OUTPUT:-0}" = "1" ]; then
    open "${EXPORT_PATH}"
fi
