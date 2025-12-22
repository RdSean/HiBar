#!/bin/bash

# 设置错误即停止
set -e

# 项目名称和路径
PROJECT_NAME="HiBar"
SCHEME_NAME="HiBar"
BUILD_DIR="./build"
ARCHIVE_PATH="${BUILD_DIR}/${PROJECT_NAME}.xcarchive"
EXPORT_PATH="${BUILD_DIR}/Export"

echo "🚀 开始打包流程..."

# 1. 清理旧编译产物
echo "清理旧文件..."
rm -rf "${BUILD_DIR}"
mkdir -p "${EXPORT_PATH}"

# 2. 归档 (Archive)
echo "正在归档项目 (Release)..."
# 注意：CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO 用于无证书环境
xcodebuild archive \
    -project "${PROJECT_NAME}.xcodeproj" \
    -scheme "${SCHEME_NAME}" \
    -configuration Release \
    -archivePath "${ARCHIVE_PATH}" \
    -quiet \
    CODE_SIGN_IDENTITY="" \
    CODE_SIGNING_REQUIRED=NO \
    AD_HOC_CODE_SIGNING_ALLOWED=YES

# 3. 导出 App (手动提取)
echo "正在导出 .app 文件..."
APP_SOURCE="${ARCHIVE_PATH}/Products/Applications/${PROJECT_NAME}.app"

if [ -d "${APP_SOURCE}" ]; then
    cp -r "${APP_SOURCE}" "${EXPORT_PATH}/"
else
    echo "❌ 归档中未找到 .app 文件"
    exit 1
fi

# 4. 压缩为 ZIP
APP_PATH="${EXPORT_PATH}/${PROJECT_NAME}.app"
ZIP_NAME="${PROJECT_NAME}.zip"

if [ -d "${APP_PATH}" ]; then
    echo "正在创建压缩包..."
    cd "${EXPORT_PATH}"
    zip -r "../../${ZIP_NAME}" "${PROJECT_NAME}.app"
    cd ../..
    
    echo "✅ 打包成功！"
    echo "📂 产物位置:"
    echo "   - App: ${APP_PATH}"
    echo "   - Zip: ./${ZIP_NAME}"
    
    # 打开所在文件夹
    open .
else
    echo "❌ 导出失败，未找到 .app 文件"
    exit 1
fi
