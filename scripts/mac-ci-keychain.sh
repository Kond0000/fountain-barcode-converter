#!/bin/zsh
# Only the protected GitHub-hosted Mac runner may run these steps.
set -euo pipefail
umask 077
[[ "$GITHUB_ACTIONS" == true && "$RUNNER_ENVIRONMENT" == github-hosted && "$GITHUB_REF" == refs/heads/main ]]
keychain="$RUNNER_TEMP/label-print.keychain-db"
p12="$RUNNER_TEMP/label-print.p12"
private="$RUNNER_TEMP/label-print-sparkle"
if [[ "$1" == cleanup ]]; then
  rm -f -- "$p12" "$private"
  if [[ -f "$keychain" ]]; then
    security delete-keychain "$keychain"
  fi
  exit 0
fi
[[ "$1" == setup ]]
team=$(plutil -extract team raw -o - macos/release.json)
password=$(openssl rand -hex 24)
print -r -- "::add-mask::$password"
security create-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 7200 "$keychain"
security unlock-keychain -p "$password" "$keychain"
security list-keychains -d user -s "$keychain" "$HOME/Library/Keychains/login.keychain-db"
security default-keychain -d user -s "$keychain"
print -rn -- "$DEVELOPER_ID_P12" | /usr/bin/base64 -D > "$p12"
security import "$p12" -k "$keychain" -P "$DEVELOPER_ID_PASSWORD" -T /usr/bin/codesign >/dev/null
rm -f "$p12"
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" >/dev/null
identity=$(security find-identity -v -p codesigning "$keychain" |
  awk -v team="($team)" '/Developer ID Application:/ && index($0,team){print $2}')
[[ "$identity" =~ '^[0-9A-F]{40}$' ]] || { print -u2 "Developer ID Applicationのチームを確認してください"; exit 1; }

print -rn -- "$SPARKLE_PRIVATE_KEY" > "$private"
xcrun notarytool store-credentials label-print-notary --apple-id "$APPLE_ID" \
  --team-id "$team" --password "$APPLE_APP_PASSWORD" >/dev/null
print -r -- "LABEL_PRINT_DEVELOPER_ID=$identity" >> "$GITHUB_ENV"
print -r -- "LABEL_PRINT_SPARKLE_KEY_FILE=$private" >> "$GITHUB_ENV"
