#!/bin/zsh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
BIN="$ROOT/bin"
APP="$ROOT/XiaomiMouseBar.app"
mkdir -p "$BIN"

echo "[1/5] 编译 XiaomiMouseCore..."
swiftc -parse-as-library -emit-module -emit-library \
  -O \
  -module-name XiaomiMouseCore \
  -Xlinker -install_name -Xlinker "@rpath/libXiaomiMouseCore.dylib" \
  -o "$BIN/libXiaomiMouseCore.dylib" \
  -emit-module-path "$BIN/XiaomiMouseCore.swiftmodule" \
  "$ROOT/Sources/XiaomiMouseCore/"*.swift

echo "[2/5] 编译 XiaomiMouseSystem..."
swiftc -parse-as-library -emit-module -emit-library \
  -O \
  -module-name XiaomiMouseSystem \
  -I "$BIN" -L "$BIN" -lXiaomiMouseCore \
  -Xlinker -install_name -Xlinker "@rpath/libXiaomiMouseSystem.dylib" \
  -framework IOKit -framework Foundation -framework CoreGraphics -framework ApplicationServices \
  -o "$BIN/libXiaomiMouseSystem.dylib" \
  -emit-module-path "$BIN/XiaomiMouseSystem.swiftmodule" \
  "$ROOT/Sources/XiaomiMouseSystem/"*.swift

echo "[3/5] 运行单元测试..."
swiftc \
  -I "$BIN" -L "$BIN" -lXiaomiMouseCore \
  -Xlinker -rpath -Xlinker "@executable_path" \
  -o "$BIN/xiaomi-mouse-tests" \
  "$ROOT/Tests/main.swift"
"$BIN/xiaomi-mouse-tests"

echo "[4/5] 编译 xiaomi-mouse CLI..."
swiftc \
  -O \
  -I "$BIN" -L "$BIN" -lXiaomiMouseCore -lXiaomiMouseSystem \
  -Xlinker -rpath -Xlinker "@executable_path" \
  -Xlinker -rpath -Xlinker "@executable_path/../Frameworks" \
  -framework IOKit -framework Foundation -framework CoreGraphics -framework ApplicationServices \
  -o "$BIN/xiaomi-mouse" \
  "$ROOT/Sources/xiaomi-mouse/"*.swift

echo "[5/5] 打包并签名 XiaomiMouseBar.app..."
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks" "$APP/Contents/Resources"
cp "$ROOT/Sources/XiaomiMouseBar/Info.plist" "$APP/Contents/Info.plist"
if [[ -f "$ROOT/Sources/XiaomiMouseBar/AppIcon.icns" ]]; then
  cp "$ROOT/Sources/XiaomiMouseBar/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi
cp "$BIN/libXiaomiMouseCore.dylib" "$APP/Contents/Frameworks/"
cp "$BIN/libXiaomiMouseSystem.dylib" "$APP/Contents/Frameworks/"
cp "$BIN/xiaomi-mouse" "$APP/Contents/MacOS/xiaomi-mouse"

swiftc \
  -O \
  -I "$BIN" -L "$BIN" -lXiaomiMouseCore -lXiaomiMouseSystem \
  -Xlinker -rpath -Xlinker "@executable_path/../Frameworks" \
  -framework AppKit -framework SwiftUI -framework IOKit -framework Foundation -framework UserNotifications \
  -o "$APP/Contents/MacOS/XiaomiMouseBar" \
  "$ROOT/Sources/XiaomiMouseBar/"*.swift

codesign --force --deep --sign - "$APP"

echo "构建完成："
echo "  菜单栏应用: $APP"
echo "  命令行工具: $BIN/xiaomi-mouse"
