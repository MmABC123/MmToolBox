#!/usr/bin/env zsh
# Builds MmToolBox from this folder and installs it into Applications. Run it again to update.
#   zsh scripts/install.sh
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
BUNDLE_ID="com.fiveamai.MmToolBox"
OLD_BUNDLE_ID="com.fiveamai.Fanline"
HELPER="/Library/PrivilegedHelperTools/com.fiveamai.mm-smc-helper"

# Messages follow the Mac's first preferred language.
if [[ "$(defaults read -g AppleLanguages 2>/dev/null | sed -n 2p)" == *zh* ]]; then ZH=1; else ZH=0; fi
say()  { if (( ZH )); then print -- "==> $2"; else print -- "==> $1"; fi }
fail() { if (( ZH )); then print -u2 -- "✗ $2"; else print -u2 -- "✗ $1"; fi; exit 1; }

[[ "$(sysctl -n hw.optional.arm64 2>/dev/null)" == 1 ]] ||
  fail "MmToolBox needs an Apple Silicon Mac (M1 or later)." \
       "MmToolBox 只支持 Apple 芯片的 Mac（M1 及更新）。"

OS_VERSION="$(sw_vers -productVersion)"
(( ${OS_VERSION%%.*} >= 14 )) ||
  fail "MmToolBox needs macOS 14 Sonoma or later; this Mac runs $OS_VERSION." \
       "MmToolBox 需要 macOS 14 Sonoma 或更新版本，这台 Mac 是 $OS_VERSION。"

if ! xcode-select -p >/dev/null 2>&1; then
  say "Apple's Command Line Tools are needed to build MmToolBox. In the window that opens, click Install, wait for it to finish, then run this script again." \
      "编译 MmToolBox 需要 Apple 命令行工具。请在弹出的窗口里点「安装」，装完后再运行一次这个脚本。"
  xcode-select --install 2>/dev/null || true
  exit 1
fi

say "Building MmToolBox (about a minute)..." "正在编译 MmToolBox（约一分钟）..."
zsh "$ROOT_DIR/scripts/build_app.sh"

# /Applications is writable for administrator accounts; standard accounts get ~/Applications.
if [[ -w /Applications ]]; then DEST_DIR="/Applications"; else DEST_DIR="$HOME/Applications"; mkdir -p "$DEST_DIR"; fi
DEST="$DEST_DIR/MmToolBox.app"

if [[ -e "$DEST" ]]; then
  existing="$(defaults read "$DEST/Contents/Info" CFBundleIdentifier 2>/dev/null || true)"
  [[ "$existing" == "$BUNDLE_ID" ]] ||
    fail "$DEST already exists and isn't MmToolBox. Move it away, then run this script again." \
         "$DEST 已存在，但不是 MmToolBox。请先把它移走，再运行一次这个脚本。"
fi

# Quitting hands the fan back to macOS, so nothing is left pinned while the app is replaced.
# quit_app <bundle id> <process name>
quit_app() {
  pgrep -xq "$2" || return 0
  say "Quitting the running $2..." "正在退出运行中的 $2..."
  for _ in {1..10}; do
    osascript -e "quit app id \"$1\"" >/dev/null 2>&1 || true
    sleep 1
    pgrep -xq "$2" || break
  done
  if pgrep -xq "$2"; then
    fail "$2 didn't quit. Quit it from its menu bar icon, then run this script again." \
         "$2 没有退出。请从菜单栏图标里退出它，再运行一次这个脚本。"
  fi
}
quit_app "$BUNDLE_ID" MmToolBox
# This app used to be called Fanline; take the old copy out so the two never drive the fan at once.
quit_app "$OLD_BUNDLE_ID" Fanline
for old_app in "/Applications/Fanline.app" "$HOME/Applications/Fanline.app"; do
  [[ -e "$old_app" ]] || continue
  if [[ "$(defaults read "$old_app/Contents/Info" CFBundleIdentifier 2>/dev/null || true)" == "$OLD_BUNDLE_ID" ]]; then
    say "Removing the old Fanline ($old_app); MmToolBox replaces it and keeps its settings." \
        "正在删除旧版 Fanline（$old_app），MmToolBox 会接替它并沿用原来的设置。"
    rm -rf "$old_app"
  fi
done

say "Installing to $DEST" "正在安装到 $DEST"
rm -rf "$DEST"
ditto "$ROOT_DIR/MmToolBox.app" "$DEST"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST" >/dev/null 2>&1 || true

# The app installs the fan helper once and never replaces it, so an update has to refresh it here.
NEW_HELPER="$DEST/Contents/MacOS/mm-smc-helper"
if [[ -e "$HELPER" ]] && ! cmp -s "$NEW_HELPER" "$HELPER"; then
  say "The fan helper changed in this version. Enter your Mac login password to update it (nothing shows while you type)." \
      "这个版本的风扇辅助程序有更新。请输入 Mac 开机密码来更新它（输入时屏幕上不会显示）。"
  sudo install -o root -g wheel -m 4755 "$NEW_HELPER" "$HELPER"
fi

open "$DEST"
if [[ -e "$HELPER" ]]; then
  say "Done. MmToolBox is in your menu bar (top right of the screen)." "完成。MmToolBox 在屏幕右上角的菜单栏里。"
  exit 0
fi
say "Done. MmToolBox is in your menu bar (top right of the screen). To let it control the fan, click \"Unlock fan control\" and enter your Mac password once." \
    "完成。MmToolBox 在屏幕右上角的菜单栏里。想让它控制风扇，点「解锁风扇控制」并输入一次 Mac 开机密码。"
