#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/Sources/MacMouseCenter/Info.plist")}"
STAGE="$ROOT/.build-release"
DIST="$ROOT/dist"
APP_NAME="MacMouseCenter.app"
APP_OUT="$ROOT/$APP_NAME"
BUNDLE_DIR="$STAGE/MacMouseCenter-${VERSION}-macos-universal"
DMG_STAGE="$STAGE/dmg-root"
DMG_OUT="$DIST/MacMouseCenter-${VERSION}-macos-universal.dmg"
ZIP_OUT="$DIST/MacMouseCenter-${VERSION}-macos-universal.zip"

CORE_SOURCES=("$ROOT"/Sources/MacMouseCore/*.swift "$ROOT"/Sources/MacMouseCore/Protocols/*.swift)
SYS_SOURCES=("$ROOT"/Sources/MacMouseSystem/*.swift "$ROOT"/Sources/MacMouseSystem/Drivers/*.swift)
APP_SOURCES=("$ROOT"/Sources/MacMouseCenter/*.swift "$ROOT"/Sources/MacMouseCenter/Settings/*.swift)

rm -rf "$STAGE"
mkdir -p "$STAGE/arm64" "$STAGE/x86_64" "$STAGE/universal" "$DIST" "$ROOT/bin"

build_arch() {
  local arch="$1"
  local target="${arch}-apple-macos13.0"
  local out="$STAGE/$arch"

  echo "  -> 编译 $target : MacMouseCore"
  swiftc -target "$target" -parse-as-library -emit-module -emit-library -O \
    -module-name MacMouseCore \
    -Xlinker -install_name -Xlinker "@rpath/libMacMouseCore.dylib" \
    -o "$out/libMacMouseCore.dylib" \
    -emit-module-path "$out/MacMouseCore.swiftmodule" \
    "${CORE_SOURCES[@]}"

  echo "  -> 编译 $target : MacMouseSystem"
  swiftc -target "$target" -parse-as-library -emit-module -emit-library -O \
    -module-name MacMouseSystem \
    -I "$out" -L "$out" -lMacMouseCore \
    -Xlinker -install_name -Xlinker "@rpath/libMacMouseSystem.dylib" \
    -framework IOKit -framework Foundation -framework CoreGraphics -framework ApplicationServices -framework AppKit \
    -o "$out/libMacMouseSystem.dylib" \
    -emit-module-path "$out/MacMouseSystem.swiftmodule" \
    "${SYS_SOURCES[@]}"

  echo "  -> 编译 $target : mac-mouse-center CLI"
  swiftc -target "$target" -O \
    -I "$out" -L "$out" -lMacMouseCore -lMacMouseSystem \
    -Xlinker -rpath -Xlinker "@executable_path" \
    -Xlinker -rpath -Xlinker "@executable_path/../Frameworks" \
    -framework IOKit -framework Foundation -framework CoreGraphics -framework ApplicationServices -framework AppKit \
    -o "$out/mac-mouse-center" \
    "$ROOT/Sources/mac-mouse-center/"*.swift

  echo "  -> 编译 $target : MacMouseCenter App"
  swiftc -target "$target" -O \
    -I "$out" -L "$out" -lMacMouseCore -lMacMouseSystem \
    -Xlinker -rpath -Xlinker "@executable_path/../Frameworks" \
    -framework AppKit -framework SwiftUI -framework IOKit -framework Foundation -framework UserNotifications \
    -o "$out/MacMouseCenter" \
    "${APP_SOURCES[@]}"
}

echo "[1/6] 构建 arm64 与 x86_64 双架构（macOS 13.0+）..."
build_arch arm64
build_arch x86_64

echo "[2/6] 运行本机 Core + System Mock 单元测试..."
HOST_ARCH="$(uname -m)"
swiftc -target "${HOST_ARCH}-apple-macos13.0" \
  -I "$STAGE/$HOST_ARCH" -L "$STAGE/$HOST_ARCH" -lMacMouseCore -lMacMouseSystem \
  -Xlinker -rpath -Xlinker "$STAGE/$HOST_ARCH" \
  -framework IOKit -framework Foundation -framework CoreGraphics -framework ApplicationServices -framework AppKit \
  -o "$STAGE/mac-mouse-tests" \
  "$ROOT/Tests/main.swift"
"$STAGE/mac-mouse-tests"

echo "[3/6] 合并 Universal Binary (arm64 + x86_64)..."
for bin_name in libMacMouseCore.dylib libMacMouseSystem.dylib mac-mouse-center MacMouseCenter; do
  lipo -create "$STAGE/arm64/$bin_name" "$STAGE/x86_64/$bin_name" -output "$STAGE/universal/$bin_name"
done
cp "$STAGE/universal/libMacMouseCore.dylib" "$ROOT/bin/"
cp "$STAGE/universal/libMacMouseSystem.dylib" "$ROOT/bin/"
cp "$STAGE/universal/mac-mouse-center" "$ROOT/bin/"
ln -sf "mac-mouse-center" "$ROOT/bin/xiaomi-mouse"

echo "[4/6] 组装并签名 Universal $APP_NAME..."
if [[ ! -f "$ROOT/Sources/MacMouseCenter/AppIcon.icns" ]]; then
  swift "$ROOT/scripts/make_icon.swift" "$ROOT/Sources/MacMouseCenter"
  iconutil -c icns "$ROOT/Sources/MacMouseCenter/AppIcon.iconset" -o "$ROOT/Sources/MacMouseCenter/AppIcon.icns"
  rm -rf "$ROOT/Sources/MacMouseCenter/AppIcon.iconset"
fi

rm -rf "$APP_OUT"
mkdir -p "$APP_OUT/Contents/MacOS" "$APP_OUT/Contents/Frameworks" "$APP_OUT/Contents/Resources"
cp "$ROOT/Sources/MacMouseCenter/Info.plist" "$APP_OUT/Contents/Info.plist"
cp "$ROOT/Sources/MacMouseCenter/AppIcon.icns" "$APP_OUT/Contents/Resources/AppIcon.icns"
cp "$STAGE/universal/libMacMouseCore.dylib" "$APP_OUT/Contents/Frameworks/"
cp "$STAGE/universal/libMacMouseSystem.dylib" "$APP_OUT/Contents/Frameworks/"
cp "$STAGE/universal/MacMouseCenter" "$APP_OUT/Contents/MacOS/MacMouseCenter"
cp "$STAGE/universal/mac-mouse-center" "$APP_OUT/Contents/MacOS/mac-mouse-center"
ln -sf "mac-mouse-center" "$APP_OUT/Contents/MacOS/xiaomi-mouse"

codesign --force --deep --sign - "$APP_OUT"
codesign --verify --deep --strict "$APP_OUT"

echo "[5/6] 生成 DMG 安装镜像与便携 ZIP..."
mkdir -p "$DMG_STAGE"
ditto "$APP_OUT" "$DMG_STAGE/$APP_NAME"
ln -s /Applications "$DMG_STAGE/Applications"
cat <<'EOF' > "$DMG_STAGE/使用说明.txt"
外设控制台（Mac Mouse & Keyboard Center v4.0）macOS 通用版（支持 Apple Silicon & Intel，macOS 13+）

安装方法：
1. 将左侧 MacMouseCenter.app 拖到右侧 Applications（应用程序）文件夹。
2. 双击打开即可；顶部菜单栏左键打开主窗口，右键弹出快捷控制菜单（切 DPI / 回报率 / 滚轮 / 键盘布局）。
3. 若首次打开遇到系统未签名拦截，右键 App →「打开」，或在终端运行：
   xattr -cr /Applications/MacMouseCenter.app

命令行工具（已内置于 App 中）：
  /Applications/MacMouseCenter.app/Contents/MacOS/mac-mouse-center
  # 可选建软链到 PATH：
  ln -sf /Applications/MacMouseCenter.app/Contents/MacOS/mac-mouse-center ~/.local/bin/mac-mouse-center

核心能力：
- 插件化品牌驱动注册表（小米 X1/X2 / 电竞鼠标 2 / 4 Pro、狼蛛 AULA SC580、罗技 HID++ 2.0、雷蛇 OpenRazer、华硕 ROG/TUF、海盗船 Bragi、HyperX、CompX 全家桶、WLmouse/G-Wolves、赛睿、Apple、蓝牙/BLE 及声明式 v2 JSON 插件）
- 外接鼠标滚轮独立反向 + 120Hz 平滑滚动 + 侧键映射 + 按 App 排除清单 + 休眠唤醒自动自愈
- 全品牌外接键盘内核级独立改键（Alt↔Win、Caps Lock、重复速度、F1–F12）+ 复合 2.4G 接收器双面板切换
- 后台自适应省电轮询 + 简体中文 / English 实时切换 + 开源仓库 https://github.com/WhiteCatNa/mac-mouse-center (MIT)
EOF

rm -f "$DMG_OUT" "$ZIP_OUT"
hdiutil create \
  -volname "MacMouseCenter ${VERSION}" \
  -srcfolder "$DMG_STAGE" \
  -ov \
  -fs HFS+ \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$DMG_OUT" >/dev/null

mkdir -p "$BUNDLE_DIR/cli" "$BUNDLE_DIR/docs"
ditto "$APP_OUT" "$BUNDLE_DIR/$APP_NAME"
cp "$STAGE/universal/mac-mouse-center" "$BUNDLE_DIR/cli/"
cp "$STAGE/universal/libMacMouseCore.dylib" "$BUNDLE_DIR/cli/"
cp "$STAGE/universal/libMacMouseSystem.dylib" "$BUNDLE_DIR/cli/"
cp "$ROOT/README.md" "$BUNDLE_DIR/"
if [[ -f "$ROOT/README_EN.md" ]]; then cp "$ROOT/README_EN.md" "$BUNDLE_DIR/"; fi
cp "$ROOT/docs/protocol-guide.md" "$BUNDLE_DIR/docs/"

(cd "$STAGE" && ditto -c -k --sequesterRsrc --keepParent "MacMouseCenter-${VERSION}-macos-universal" "$ZIP_OUT")

echo "[6/6] 生成 SHA256 校验清单并清理临时构建目录..."
(cd "$DIST" && shasum -a 256 "$(basename "$DMG_OUT")" "$(basename "$ZIP_OUT")" > "$DIST/SHA256SUMS.txt")
rm -rf "$STAGE"

echo "打包完成："
ls -lh "$DIST"
cat "$DIST/SHA256SUMS.txt"
