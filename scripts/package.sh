#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/Sources/XiaomiMouseBar/Info.plist")}"
STAGE="$ROOT/.build-release"
DIST="$ROOT/dist"
APP_NAME="XiaomiMouseBar.app"
APP_OUT="$ROOT/$APP_NAME"
BUNDLE_DIR="$STAGE/XiaomiMouseBar-${VERSION}-macos-universal"
DMG_STAGE="$STAGE/dmg-root"
DMG_OUT="$DIST/XiaomiMouseBar-${VERSION}-macos-universal.dmg"
ZIP_OUT="$DIST/XiaomiMouseBar-${VERSION}-macos-universal.zip"

rm -rf "$STAGE"
mkdir -p "$STAGE/arm64" "$STAGE/x86_64" "$STAGE/universal" "$DIST" "$ROOT/bin"

build_arch() {
  local arch="$1"
  local target="${arch}-apple-macos13.0"
  local out="$STAGE/$arch"

  echo "  -> 编译 $target : XiaomiMouseCore"
  swiftc -target "$target" -parse-as-library -emit-module -emit-library -O \
    -module-name XiaomiMouseCore \
    -Xlinker -install_name -Xlinker "@rpath/libXiaomiMouseCore.dylib" \
    -o "$out/libXiaomiMouseCore.dylib" \
    -emit-module-path "$out/XiaomiMouseCore.swiftmodule" \
    "$ROOT/Sources/XiaomiMouseCore/"*.swift

  echo "  -> 编译 $target : XiaomiMouseSystem"
  swiftc -target "$target" -parse-as-library -emit-module -emit-library -O \
    -module-name XiaomiMouseSystem \
    -I "$out" -L "$out" -lXiaomiMouseCore \
    -Xlinker -install_name -Xlinker "@rpath/libXiaomiMouseSystem.dylib" \
    -framework IOKit -framework Foundation -framework CoreGraphics -framework ApplicationServices \
    -o "$out/libXiaomiMouseSystem.dylib" \
    -emit-module-path "$out/XiaomiMouseSystem.swiftmodule" \
    "$ROOT/Sources/XiaomiMouseSystem/"*.swift

  echo "  -> 编译 $target : xiaomi-mouse CLI"
  swiftc -target "$target" -O \
    -I "$out" -L "$out" -lXiaomiMouseCore -lXiaomiMouseSystem \
    -Xlinker -rpath -Xlinker "@executable_path" \
    -Xlinker -rpath -Xlinker "@executable_path/../Frameworks" \
    -framework IOKit -framework Foundation -framework CoreGraphics -framework ApplicationServices \
    -o "$out/xiaomi-mouse" \
    "$ROOT/Sources/xiaomi-mouse/"*.swift

  echo "  -> 编译 $target : XiaomiMouseBar App"
  swiftc -target "$target" -O \
    -I "$out" -L "$out" -lXiaomiMouseCore -lXiaomiMouseSystem \
    -Xlinker -rpath -Xlinker "@executable_path/../Frameworks" \
    -framework AppKit -framework SwiftUI -framework IOKit -framework Foundation -framework UserNotifications \
    -o "$out/XiaomiMouseBar" \
    "$ROOT/Sources/XiaomiMouseBar/"*.swift
}

echo "[1/6] 构建 arm64 与 x86_64 双架构（macOS 13.0+）..."
build_arch arm64
build_arch x86_64

echo "[2/6] 运行本机单元测试..."
HOST_ARCH="$(uname -m)"
swiftc -target "${HOST_ARCH}-apple-macos13.0" \
  -I "$STAGE/$HOST_ARCH" -L "$STAGE/$HOST_ARCH" -lXiaomiMouseCore \
  -Xlinker -rpath -Xlinker "$STAGE/$HOST_ARCH" \
  -o "$STAGE/xiaomi-mouse-tests" \
  "$ROOT/Tests/main.swift"
"$STAGE/xiaomi-mouse-tests"

echo "[3/6] 合并 Universal Binary (arm64 + x86_64)..."
for bin_name in libXiaomiMouseCore.dylib libXiaomiMouseSystem.dylib xiaomi-mouse XiaomiMouseBar; do
  lipo -create "$STAGE/arm64/$bin_name" "$STAGE/x86_64/$bin_name" -output "$STAGE/universal/$bin_name"
done
cp "$STAGE/universal/libXiaomiMouseCore.dylib" "$ROOT/bin/"
cp "$STAGE/universal/libXiaomiMouseSystem.dylib" "$ROOT/bin/"
cp "$STAGE/universal/xiaomi-mouse" "$ROOT/bin/"

echo "[4/6] 组装并签名 Universal $APP_NAME..."
if [[ ! -f "$ROOT/Sources/XiaomiMouseBar/AppIcon.icns" ]]; then
  swift "$ROOT/scripts/make_icon.swift" "$ROOT/Sources/XiaomiMouseBar"
  iconutil -c icns "$ROOT/Sources/XiaomiMouseBar/AppIcon.iconset" -o "$ROOT/Sources/XiaomiMouseBar/AppIcon.icns"
  rm -rf "$ROOT/Sources/XiaomiMouseBar/AppIcon.iconset"
fi

rm -rf "$APP_OUT"
mkdir -p "$APP_OUT/Contents/MacOS" "$APP_OUT/Contents/Frameworks" "$APP_OUT/Contents/Resources"
cp "$ROOT/Sources/XiaomiMouseBar/Info.plist" "$APP_OUT/Contents/Info.plist"
cp "$ROOT/Sources/XiaomiMouseBar/AppIcon.icns" "$APP_OUT/Contents/Resources/AppIcon.icns"
cp "$STAGE/universal/libXiaomiMouseCore.dylib" "$APP_OUT/Contents/Frameworks/"
cp "$STAGE/universal/libXiaomiMouseSystem.dylib" "$APP_OUT/Contents/Frameworks/"
cp "$STAGE/universal/XiaomiMouseBar" "$APP_OUT/Contents/MacOS/XiaomiMouseBar"
cp "$STAGE/universal/xiaomi-mouse" "$APP_OUT/Contents/MacOS/xiaomi-mouse"

codesign --force --deep --sign - "$APP_OUT"
codesign --verify --deep --strict "$APP_OUT"

echo "[5/6] 生成 DMG 安装镜像与便携 ZIP..."
mkdir -p "$DMG_STAGE"
ditto "$APP_OUT" "$DMG_STAGE/$APP_NAME"
ln -s /Applications "$DMG_STAGE/Applications"
cat <<'EOF' > "$DMG_STAGE/使用说明.txt"
外设控制台（Mac Mouse & Keyboard Center v3.0）macOS 通用版（支持 Apple Silicon & Intel，macOS 13+）

安装方法：
1. 将左侧 XiaomiMouseBar.app 拖到右侧 Applications（应用程序）文件夹。
2. 双击打开即可；顶部菜单栏会实时显示电量（低电变红，充电显示绿色闪电）。
3. 若首次打开遇到系统未签名拦截，右键 App →「打开」，或在终端运行：
   xattr -cr /Applications/XiaomiMouseBar.app

命令行工具（已内置于 App 中）：
  /Applications/XiaomiMouseBar.app/Contents/MacOS/xiaomi-mouse
  # 可选建软链到 PATH：
  ln -sf /Applications/XiaomiMouseBar.app/Contents/MacOS/xiaomi-mouse ~/.local/bin/xiaomi-mouse

核心功能与全品牌鼠标/键盘兼容能力：
- 全品牌所有外接键盘（USB / 2.4G / 蓝牙，内置 60+ 厂商识别）：
  • 按键盘独立的 Windows 布局（互换 Alt↔Command，不影响 MacBook 内置键盘）
  • Caps Lock 重映射（Control ⌃ / Escape ⎋ / 禁用），基于 macOS 原生 hidutil 免权限内核级生效
  • 极速按键重复速度、重复前延迟、长按连续输入、F1–F12 标准功能键切换
- 全品牌所有鼠标（USB 有线 / 2.4G / 蓝牙与 BLE）：
  • 仅反转外接鼠标滚轮（触控板保持自然滚动）+ 120Hz 平滑滚动 + 步进倍率
  • 侧键/中键全局映射（⌘[/⌘]/调度中心/切桌面/复制/粘贴/截屏/显示桌面）
  • 多鼠标独立手感记忆、电量走势曲线、续航估算与低电/充满 macOS 系统通知
- 板载读写品牌：小米 X1/X2（含指示灯色与按键映射）、狼蛛 AULA SC580 三模、小米电竞鼠标 2、罗技 HID++ 2.0、雷蛇 OpenRazer
- 无线电量品牌：华硕 ASUS ROG/TUF（鼠标+键盘）、海盗船 Corsair Bragi、HyperX NGENUITY、赛睿 SteelSeries、CompX 全家桶（VGN/VXE/ATK/迈从/Pulsar/Hitscan/Lamzu/G-Wolves/WLmouse）、Apple Magic Mouse/Keyboard 及所有蓝牙/BLE 外设
- 开源仓库：https://github.com/WhiteCatNa/mac-mouse-center (MIT License)
- 小米电竞鼠标 2 (2717:5110/5111)：电量/充电/温度/固件/序列号 + 板载读写（回报率/DPI/Motion Sync）
- 罗技 HID++ 2.0 (0x046D) & 雷蛇 Razer (0x1532)：电量/充电 + 板载 DPI 与回报率读写
- CompX/VGN/ATK/迈从 (0x3554/0x373B)、赛睿 SteelSeries (0x1038)、Apple Magic Mouse、小米无线鼠标 4 Pro 及所有蓝牙鼠标：自动读取实时电量与状态
EOF

rm -f "$DMG_OUT" "$ZIP_OUT"
hdiutil create \
  -volname "鼠标控制台 ${VERSION}" \
  -srcfolder "$DMG_STAGE" \
  -ov \
  -fs HFS+ \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$DMG_OUT" >/dev/null

mkdir -p "$BUNDLE_DIR/cli" "$BUNDLE_DIR/docs"
ditto "$APP_OUT" "$BUNDLE_DIR/$APP_NAME"
cp "$STAGE/universal/xiaomi-mouse" "$BUNDLE_DIR/cli/"
cp "$STAGE/universal/libXiaomiMouseCore.dylib" "$BUNDLE_DIR/cli/"
cp "$STAGE/universal/libXiaomiMouseSystem.dylib" "$BUNDLE_DIR/cli/"
cp "$ROOT/README.md" "$BUNDLE_DIR/"
cp "$ROOT/docs/protocol-guide.md" "$BUNDLE_DIR/docs/"
cat <<'EOF' > "$BUNDLE_DIR/install.sh"
#!/bin/zsh
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
pkill -x XiaomiMouseBar 2>/dev/null || true
rm -rf /Applications/XiaomiMouseBar.app
ditto "$DIR/XiaomiMouseBar.app" /Applications/XiaomiMouseBar.app
mkdir -p "$HOME/.local/bin"
ln -sf /Applications/XiaomiMouseBar.app/Contents/MacOS/xiaomi-mouse "$HOME/.local/bin/xiaomi-mouse"
echo "安装完成："
echo "  应用: /Applications/XiaomiMouseBar.app"
echo "  CLI : $HOME/.local/bin/xiaomi-mouse"
open /Applications/XiaomiMouseBar.app
EOF
chmod +x "$BUNDLE_DIR/install.sh"

ditto -c -k --sequesterRsrc --keepParent "$BUNDLE_DIR" "$ZIP_OUT"

echo "[6/6] 生成 SHA256 校验清单并清理临时构建目录..."
(
  cd "$DIST"
  shasum -a 256 "$(basename "$DMG_OUT")" "$(basename "$ZIP_OUT")" > SHA256SUMS.txt
)
rm -rf "$STAGE"

echo "打包完成："
ls -lh "$DIST"
cat "$DIST/SHA256SUMS.txt"
