#!/bin/zsh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
BIN="$ROOT/bin"
APP="$ROOT/MacMouseCenter.app"
mkdir -p "$BIN"

CORE_SOURCES=("$ROOT"/Sources/MacMouseCore/*.swift "$ROOT"/Sources/MacMouseCore/Protocols/*.swift)
SYS_SOURCES=("$ROOT"/Sources/MacMouseSystem/*.swift "$ROOT"/Sources/MacMouseSystem/Drivers/*.swift)
APP_SOURCES=("$ROOT"/Sources/MacMouseCenter/*.swift "$ROOT"/Sources/MacMouseCenter/Settings/*.swift)

echo "[1/5] 编译 MacMouseCore..."
swiftc -parse-as-library -emit-module -emit-library \
  -O \
  -module-name MacMouseCore \
  -Xlinker -install_name -Xlinker "@rpath/libMacMouseCore.dylib" \
  -o "$BIN/libMacMouseCore.dylib" \
  -emit-module-path "$BIN/MacMouseCore.swiftmodule" \
  "${CORE_SOURCES[@]}"

echo "[2/5] 编译 MacMouseSystem..."
swiftc -parse-as-library -emit-module -emit-library \
  -O \
  -module-name MacMouseSystem \
  -I "$BIN" -L "$BIN" -lMacMouseCore \
  -Xlinker -install_name -Xlinker "@rpath/libMacMouseSystem.dylib" \
  -framework IOKit -framework Foundation -framework CoreGraphics -framework ApplicationServices -framework AppKit \
  -o "$BIN/libMacMouseSystem.dylib" \
  -emit-module-path "$BIN/MacMouseSystem.swiftmodule" \
  "${SYS_SOURCES[@]}"

echo "[3/5] 运行 Core + System Mock 全量测试..."
swiftc \
  -I "$BIN" -L "$BIN" -lMacMouseCore -lMacMouseSystem \
  -Xlinker -rpath -Xlinker "@executable_path" \
  -framework IOKit -framework Foundation -framework CoreGraphics -framework ApplicationServices -framework AppKit \
  -o "$BIN/mac-mouse-tests" \
  "$ROOT/Tests/main.swift"
"$BIN/mac-mouse-tests"

echo "[4/5] 编译 mac-mouse-center CLI..."
swiftc \
  -O \
  -I "$BIN" -L "$BIN" -lMacMouseCore -lMacMouseSystem \
  -Xlinker -rpath -Xlinker "@executable_path" \
  -Xlinker -rpath -Xlinker "@executable_path/../Frameworks" \
  -framework IOKit -framework Foundation -framework CoreGraphics -framework ApplicationServices -framework AppKit \
  -o "$BIN/mac-mouse-center" \
  "$ROOT/Sources/mac-mouse-center/"*.swift
ln -sf "mac-mouse-center" "$BIN/xiaomi-mouse"

echo "[5/5] 打包并签名 MacMouseCenter.app..."
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks" "$APP/Contents/Resources"
cp "$ROOT/Sources/MacMouseCenter/Info.plist" "$APP/Contents/Info.plist"
if [[ -f "$ROOT/Sources/MacMouseCenter/AppIcon.icns" ]]; then
  cp "$ROOT/Sources/MacMouseCenter/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi
cp "$BIN/libMacMouseCore.dylib" "$APP/Contents/Frameworks/"
cp "$BIN/libMacMouseSystem.dylib" "$APP/Contents/Frameworks/"
cp "$BIN/mac-mouse-center" "$APP/Contents/MacOS/mac-mouse-center"
ln -sf "mac-mouse-center" "$APP/Contents/MacOS/xiaomi-mouse"

swiftc \
  -O \
  -I "$BIN" -L "$BIN" -lMacMouseCore -lMacMouseSystem \
  -Xlinker -rpath -Xlinker "@executable_path/../Frameworks" \
  -framework AppKit -framework SwiftUI -framework IOKit -framework Foundation -framework UserNotifications \
  -o "$APP/Contents/MacOS/MacMouseCenter" \
  "${APP_SOURCES[@]}"

codesign --force --deep --sign - "$APP"

echo "构建完成："
echo "  菜单栏应用: $APP"
echo "  命令行工具: $BIN/mac-mouse-center (兼容别名: $BIN/xiaomi-mouse)"
