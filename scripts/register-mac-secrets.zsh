#!/bin/zsh
# Interactive, one-time setup on the original signing Mac. No secrets in git or logs.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
[[ -t 0 && -t 1 ]] || { print -u2 'このMacのターミナルから実行してください。'; exit 1; }
repo=$(git remote get-url origin | sed -E 's#^https://github.com/##;s/\.git$//')
env_name=mac-release
[[ "$(gh api "repos/$repo" --jq '.id')" == '1338079560' ]] || exit 1
[[ "$(gh api "repos/$repo/environments/$env_name/deployment-branch-policies" --jq '[.branch_policies[] | [.name,.type]]')" == '[["main","branch"]]' ]] || exit 1
print -r -- "登録先: https://github.com/$repo/settings/environments → $env_name (main限定)"
print 'このMacのLABEL PRINTのDeveloper IDとSparkleの秘密鍵を、上記のGitHub環境に暗号化して登録します。'
read -r "ok?登録する場合は yes と入力してください: "
[[ "$ok" == yes ]] || exit 1
work=$(mktemp -d "${TMPDIR:-/tmp}/label-print-secrets.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
function register() {
  gh secret set "$1" -R "$repo" --env "$env_name" || return 1
  print -u2 -- "$1 を登録しました"
}
function input_secret() {
  local value
  read -rs "value?$2: "
  print
  [[ -n "$value" ]] || { print -u2 '入力を中止しました'; return 1; }
  print -rn -- "$value" | register "$1"
}

# Export only the identity associated with this signed app. No unencrypted .p12 on disk.
app='dist-macos/release-15/LABEL PRINT.app'
codesign --verify --deep --strict "$app"
team=$(plutil -extract team raw -o - macos/release.json)
codesign --verify -R "=anchor apple generic and certificate leaf[subject.OU] = \"$team\"" "$app"
codesign -d --extract-certificates="$work/cert" "$app"
p12password=$(openssl rand -hex 32)
p12=$(print -rn -- "$p12password" | swift scripts/export-mac-identity.swift "$work/cert0")
[[ -n "$p12" && ${#p12} -lt 48000 ]] || { print -u2 '証明書の書き出しに失敗しました'; exit 1; }
print -rn -- "$p12" | register DEVELOPER_ID_P12
unset p12
print -rn -- "$p12password" | register DEVELOPER_ID_PASSWORD
unset p12password

# Verify the tools and the old feed before using the existing Sparkle key.
version=$(awk -F'"' '/^SPARKLE_VERSION=/{print $2}' scripts/build-label-print-mac-app.sh)
hash=$(awk -F'"' '/^SPARKLE_SHA256=/{print $2}' scripts/build-label-print-mac-app.sh)
account=$(awk -F'"' '/^SPARKLE_ACCOUNT=/{print $2}' scripts/build-label-print-mac-app.sh)
curl -fsSL --proto '=https' -o "$work/sparkle.tar.xz" \
  "https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-$version.tar.xz"
[[ "$(shasum -a 256 < "$work/sparkle.tar.xz" | cut -d ' ' -f1)" == "$hash" ]]
tar -xf "$work/sparkle.tar.xz" -C "$work" bin
curl -fsS https://label-print.kyto.site/updates/macos/appcast.xml -o "$work/appcast.xml"
"$work/bin/generate_keys" --account "$account" -x "$work/key"
"$work/bin/sign_update" --ed-key-file "$work/key" --verify "$work/appcast.xml"
register SPARKLE_PRIVATE_KEY < "$work/key"
rm -f "$work/key"
read -r "email?Apple Developerのメールアドレス: "
[[ "$email" == ?*@?* ]] || exit 1
print -rn -- "$email" | register APPLE_ID
input_secret APPLE_APP_PASSWORD 'Appleのアプリ用パスワード（入力は非表示）'
input_secret CLOUDFLARE_API_TOKEN '配布先のCloudflare Workers用APIトークン（入力は非表示）'
gh workflow run ci.yml --ref main -R "$repo"
print -r -- "登録が完了しました。https://github.com/$repo/actions で初回配布の結果を確認できます。"
