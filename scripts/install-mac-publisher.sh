#!/bin/zsh
# Run locally in the signing user's GUI session. Never export signing keys.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
app='dist-macos/release-15/LABEL PRINT.app'
root="$HOME/Library/Application Support/LabelPrintPublisher"
label="site.kyto.label-print.publisher"
plist="$HOME/Library/LaunchAgents/$label.plist"
domain="gui/$(id -u)"
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
: "${CLOUDFLARE_ACCOUNT_ID:?Cloudflareの配布先アカウントIDを指定してください}"
repo=$(git remote get-url origin | sed -E 's#^https://github.com/##;s/\.git$//')
[[ "$repo" =~ '^[A-Za-z0-9_-]+/[A-Za-z0-9_.-]+$' ]]
[[ "$CLOUDFLARE_ACCOUNT_ID" =~ '^[0-9a-f]{32}$' ]]
codesign --verify --strict --deep "$app"
spctl --assess -t execute "$app"
team=$(codesign -dv "$app" 2>&1 | awk -F= '/^TeamIdentifier=/{print $2}')
identity=$(security find-identity -v -p codesigning | awk -v team="($team)" '/Developer ID Application:/ && index($0,team){print $2}')
[[ "$identity" =~ '^[0-9A-F]{40}$' ]] || { print -u2 '署名証明書を一意に特定できません'; exit 1; }
# Keep monitoring main even if the notarization profile needs to be renewed.
# The release build checks the profile again before it can publish.
gh auth status --active >/dev/null
mkdir -p "$root/macos" "$root/dist-macos/site/updates/macos" "$HOME/Library/LaunchAgents"
if launchctl print "$domain/$label" >/dev/null 2>&1; then
  print -u2 "稼働中です。停止後に再設定してください: launchctl bootout $domain/$label"
  exit 1
fi
plutil -create xml1 "$root/settings.json.new"
for k v in repo "$repo" account "$CLOUDFLARE_ACCOUNT_ID" identity "$identity" \
  publicKey "$(plutil -extract SUPublicEDKey raw -o - "$app/Contents/Info.plist")" \
  bundle "$(plutil -extract CFBundleIdentifier raw -o - "$app/Contents/Info.plist")"; do
  plutil -insert "$k" -string "$v" "$root/settings.json.new"
done
plutil -convert json "$root/settings.json.new"
mv "$root/settings.json.new" "$root/settings.json"
cp macos/auto-release.mjs "$root/"
cp macos/wrangler.jsonc "$root/macos/"
cp dist-macos/release-15/updates/macos/LABEL-PRINT-mac-15.zip "$root/dist-macos/site/updates/macos/"
node "$root/auto-release.mjs" --check
plutil -create xml1 "$plist.new"
plutil -insert Label -string "$label" "$plist.new"
plutil -insert ProgramArguments -json '[]' "$plist.new"
plutil -insert ProgramArguments.0 -string "$(command -v node)" "$plist.new"
plutil -insert ProgramArguments.1 -string "$root/auto-release.mjs" "$plist.new"
plutil -insert ProgramArguments.2 -string '--publish' "$plist.new"
plutil -insert EnvironmentVariables -json '{}' "$plist.new"
plutil -insert EnvironmentVariables.PATH -string "$PATH" "$plist.new"
plutil -insert EnvironmentVariables.GIT_TERMINAL_PROMPT -string 0 "$plist.new"
plutil -insert RunAtLoad -bool YES "$plist.new"
plutil -insert StartInterval -integer 300 "$plist.new"
plutil -insert WorkingDirectory -string "$root" "$plist.new"
plutil -insert StandardOutPath -string "$root/publish.log" "$plist.new"
plutil -insert StandardErrorPath -string "$root/publish.log" "$plist.new"
plutil -lint "$plist.new"
mv "$plist.new" "$plist"
launchctl bootstrap "$domain" "$plist"
launchctl print "$domain/$label" | sed -n '1,12p'
