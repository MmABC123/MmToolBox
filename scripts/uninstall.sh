#!/usr/bin/env zsh
# Removes MmToolBox (and Fanline, its old name): hands the fan back to macOS, then deletes the app, its root helper and its settings.
# The source folder is left alone; delete it yourself afterwards.
#   zsh scripts/uninstall.sh
set -euo pipefail

BUNDLE_ID="com.fiveamai.MmToolBox"
OLD_BUNDLE_ID="com.fiveamai.Fanline"
HELPER="/Library/PrivilegedHelperTools/com.fiveamai.mm-smc-helper"

if [[ "$(defaults read -g AppleLanguages 2>/dev/null | sed -n 2p)" == *zh* ]]; then ZH=1; else ZH=0; fi
say()  { if (( ZH )); then print -- "==> $2"; else print -- "==> $1"; fi }
fail() { if (( ZH )); then print -u2 -- "✗ $2"; else print -u2 -- "✗ $1"; fi; exit 1; }

# Also removes a copy left from when the app was called Fanline.
# quit_app <bundle id> <process name>
quit_app() {
  pgrep -xq "$2" || return 0
  say "Quitting $2..." "正在退出 $2..."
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
quit_app "$OLD_BUNDLE_ID" Fanline

for app in "/Applications/MmToolBox.app" "$HOME/Applications/MmToolBox.app" \
           "/Applications/Fanline.app" "$HOME/Applications/Fanline.app"; do
  [[ -e "$app" ]] || continue
  id="$(defaults read "$app/Contents/Info" CFBundleIdentifier 2>/dev/null || true)"
  if [[ "$id" == "$BUNDLE_ID" || "$id" == "$OLD_BUNDLE_ID" ]]; then
    say "Removing $app" "正在删除 $app"
    rm -rf "$app"
  fi
done

if [[ -e "$HELPER" ]]; then
  # The helper is setuid root, so it can hand the fan back without sudo.
  "$HELPER" auto >/dev/null 2>&1 || true
  say "Removing the fan helper. Enter your Mac login password (nothing shows while you type)." \
      "正在删除风扇辅助程序。请输入 Mac 开机密码（输入时屏幕上不会显示）。"
  sudo rm -f "$HELPER"
fi

defaults delete "$BUNDLE_ID" >/dev/null 2>&1 || true
defaults delete "$OLD_BUNDLE_ID" >/dev/null 2>&1 || true

say "MmToolBox is uninstalled and the fan is back under macOS control. If it still shows under System Settings > General > Login Items, remove it there. You can now delete the MmToolBox source folder." \
    "MmToolBox 已卸载，风扇已交还 macOS 控制。如果「系统设置 › 通用 › 登录项」里还有它，在那里删掉即可。现在可以删除 MmToolBox 源码文件夹了。"
