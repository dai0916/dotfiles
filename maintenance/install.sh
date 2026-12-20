#!/bin/bash
# mac-maintenance.sh を launchd に登録する（何度実行してもよい）
#   毎月 1 日 10:00   monthly（決めごとの掃除）
#   毎日 9:30         check（空きが閾値を切ったら通知して点検を起動）
# スリープ中で時刻を過ぎた分は、起きたときに launchd が 1 回だけ実行する。
#
# monthly は起動役（~/.local/libexec/tcc-anchor の node と launch.js）を通して起動する。
# pnpm のストアなどが外付けディスクにあり、macOS はジョブの先頭のプログラムを許可の持ち主として扱うため。
# /bin/bash を先頭にすると bash にフルディスクアクセスが要る。起動役の node は外付けディスクの許可を持っている。
# 起動役が無い Mac では、これまでどおり /bin/bash から起動する。
# check は保護された場所に触らない（空きの確認・~/Library/Logs への記録・通知・orca の CLI だけ）ので、/bin/bash のまま。
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$DIR/mac-maintenance.sh"
AGENTS="$HOME/Library/LaunchAgents"
ANCHOR_DIR="$HOME/.local/libexec/tcc-anchor"
mkdir -p "$AGENTS" "$HOME/Library/Logs/mac-maintenance"
chmod +x "$SCRIPT"

xml() { local s="$1"; s="${s//&/&amp;}"; s="${s//</&lt;}"; s="${s//>/&gt;}"; printf '%s' "$s"; }

write_plist() { # label mode calendar-dict anchor|direct
  local label="$1" mode="$2" cal="$3" via="$4" path="$AGENTS/$1.plist"
  local script_x log_x prefix=""
  script_x=$(xml "$SCRIPT")
  log_x=$(xml "$HOME/Library/Logs/mac-maintenance/launchd.log")
  if [ "$via" = anchor ]; then
    if [ -x "$ANCHOR_DIR/node" ] && [ -f "$ANCHOR_DIR/launch.js" ] && [ -r "$ANCHOR_DIR/launch.js" ]; then
      prefix="<string>$(xml "$ANCHOR_DIR/node")</string><string>$(xml "$ANCHOR_DIR/launch.js")</string>"
    else
      echo "起動役が無いので /bin/bash から起動する: ${label}（外付けディスクに触るには bash の許可が要る）" >&2
    fi
  fi
  cat >"$path" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>${label}</string>
  <key>ProgramArguments</key>
  <array>${prefix}<string>/bin/bash</string><string>${script_x}</string><string>${mode}</string></array>
  <key>StartCalendarInterval</key>
  $cal
  <key>StandardOutPath</key><string>${log_x}</string>
  <key>StandardErrorPath</key><string>${log_x}</string>
</dict>
</plist>
EOF
  echo "書いた: ${path}"
}

load_plist() { # label（GUI のログインセッションが無いときは失敗するので、次のログイン後に install.sh を実行し直す）
  local path="$AGENTS/$1.plist"
  launchctl bootout "gui/$(id -u)" "$path" >/dev/null 2>&1 || true
  if launchctl bootstrap "gui/$(id -u)" "$path"; then echo "登録した: $1"; else echo "登録できなかった: $1（ログインしてから ./maintenance/install.sh を実行し直す）" >&2; return 1; fi
}

write_plist local.mac-maintenance.monthly monthly '<dict><key>Day</key><integer>1</integer><key>Hour</key><integer>10</integer><key>Minute</key><integer>0</integer></dict>' anchor
write_plist local.mac-maintenance.check check '<dict><key>Hour</key><integer>9</integer><key>Minute</key><integer>30</integer></dict>' direct

# 両方を書いてから登録する（片方の登録に失敗しても、もう片方を残す）
rc=0
load_plist local.mac-maintenance.monthly || rc=1
load_plist local.mac-maintenance.check || rc=1
exit "$rc"
