#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PACKAGE_DIR="$ROOT_DIR/macos/LabelPrintMac"
SOURCE_PLIST="$PACKAGE_DIR/Resources/Info.plist"
OUTPUT_DIR="${LABEL_PRINT_MAC_OUTPUT_DIR:-$ROOT_DIR/dist-macos}"
UPDATE_BASE_URL="https://label-print.kyto.site/updates/macos"
SPARKLE_ACCOUNT="jp.fountain.labelprint"
SPARKLE_VERSION="2.11.0"
SPARKLE_ARCHIVE_NAME="Sparkle-$SPARKLE_VERSION.tar.xz"
SPARKLE_SHA256="34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e"
MODE="${1:---local}"
SIGN_IDENTITY="-"
SWIFT_FLAGS=()

die() {
  print -ru2 -- "$1"
  exit 1
}

case "$MODE" in
  --local)
    (( $# <= 1 )) || die "使用方法: $0 [--local | --release バージョン ビルド番号]"
    ;;
  --release|--updater-preview)
    (( $# == 3 )) || die "使用方法: $0 $MODE バージョン ビルド番号"
    APP_VERSION="$2"
    BUILD_NUMBER="$3"
    [[ "$APP_VERSION" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] || die "バージョンは X.Y.Z で指定してください"
    [[ "$BUILD_NUMBER" =~ '^[1-9][0-9]{0,3}$' ]] || die "ビルド番号は4桁以内の正の整数で指定してください"
    BASE_BUILD_NUMBER=$(/usr/bin/plutil -extract CFBundleVersion raw -o - "$SOURCE_PLIST")
    (( BUILD_NUMBER > BASE_BUILD_NUMBER )) || die "ビルド番号は $BASE_BUILD_NUMBER より大きくしてください"
    OUTPUT_DIR="$OUTPUT_DIR/${MODE#--}-$BUILD_NUMBER"
    [[ ! -e "$OUTPUT_DIR" ]] || die "同じビルド番号の出力が存在します: $OUTPUT_DIR"
    if [[ "$MODE" == --release ]]; then
      SIGN_IDENTITY="${LABEL_PRINT_DEVELOPER_ID:-}"
      [[ -n "$SIGN_IDENTITY" ]] || die "LABEL_PRINT_DEVELOPER_ID に Developer ID Application の証明書名またはフィンガープリントを指定してください"
      /usr/bin/security find-identity -v -p codesigning |
        /usr/bin/awk -v identity="$SIGN_IDENTITY" '/"Developer ID Application: / {
          name = substr($0, index($0, "\"") + 1)
          sub(/"$/, "", name)
          if (name == identity || toupper($2) == toupper(identity)) matches++
        } END { exit(matches != 1) }' || die "指定された Developer ID Application をこのMacで一意に特定できません"
      NOTARY_PROFILE="${LABEL_PRINT_NOTARY_PROFILE:-label-print-notary}"
      xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" --output-format json >/dev/null ||
        die "Apple公証用のキーチェーン設定を確認してください: $NOTARY_PROFILE"
    fi
    ;;
  *) die "使用方法: $0 [--local | --release バージョン ビルド番号]" ;;
esac

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/label-print-build.XXXXXX")"
trap 'rm -rf -- "$WORK_DIR"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
APP_PATH="$WORK_DIR/LABEL PRINT.app"
ARM_BUILD_DIR="$WORK_DIR/arm64"
INTEL_BUILD_DIR="$WORK_DIR/x86_64"
export CLANG_MODULE_CACHE_PATH="$WORK_DIR/module-cache"

if [[ "$MODE" != --local ]]; then
  SPARKLE_ARCHIVE="${LABEL_PRINT_SPARKLE_ARCHIVE:-$WORK_DIR/$SPARKLE_ARCHIVE_NAME}"
  if [[ -z "${LABEL_PRINT_SPARKLE_ARCHIVE:-}" ]]; then
    /usr/bin/curl --fail --silent --show-error --location --proto '=https' --retry 2 \
      "https://github.com/sparkle-project/Sparkle/releases/download/$SPARKLE_VERSION/$SPARKLE_ARCHIVE_NAME" \
      --output "$SPARKLE_ARCHIVE"
  fi
  [[ "$(/usr/bin/shasum -a 256 < "$SPARKLE_ARCHIVE" | /usr/bin/cut -d ' ' -f 1)" == "$SPARKLE_SHA256" ]] ||
    die "SparkleのSHA-256が一致しません"
  SPARKLE_DIR="$WORK_DIR/sparkle"
  mkdir -p "$SPARKLE_DIR"
  /usr/bin/tar -xf "$SPARKLE_ARCHIVE" -C "$SPARKLE_DIR" Sparkle.framework bin
  # Keep the signing tools at a stable path for macOS Keychain permissions.
  if [[ -n "${LABEL_PRINT_SPARKLE_CACHE:-}" ]]; then
    TOOL_DIR="$LABEL_PRINT_SPARKLE_CACHE/$SPARKLE_SHA256"
    mkdir -p "$TOOL_DIR"
    for tool in sign_update generate_keys generate_appcast; do
      if ! cmp -s "$SPARKLE_DIR/bin/$tool" "$TOOL_DIR/$tool"; then
        /usr/bin/install -m 700 "$SPARKLE_DIR/bin/$tool" "$TOOL_DIR/$tool"
      fi
    done
  else
    TOOL_DIR="$SPARKLE_DIR/bin"
  fi
  if [[ "$MODE" == --release ]]; then
    SIGN_ARGS=(--account "$SPARKLE_ACCOUNT")
    if [[ -n "${LABEL_PRINT_SPARKLE_KEY_FILE:-}" ]]; then
      SIGN_ARGS=(--ed-key-file "$LABEL_PRINT_SPARKLE_KEY_FILE")
    fi
    PUBLISHED_FEED="$WORK_DIR/published.xml"
    /usr/bin/curl --fail --silent --show-error --retry 2 --output "$PUBLISHED_FEED" \
      "$UPDATE_BASE_URL/appcast.xml" || die "$UPDATE_BASE_URL の更新情報を確認できません"
    "$TOOL_DIR/sign_update" "${SIGN_ARGS[@]}" --verify "$PUBLISHED_FEED" ||
      die "公開済みの更新情報を現在のSparkle署名鍵で検証できません"
    PUBLISHED_BUILD=$(/usr/bin/xmllint --xpath 'string((//*[local-name()="item"]/*[local-name()="version"])[1])' "$PUBLISHED_FEED")
    [[ "$PUBLISHED_BUILD" =~ '^[1-9][0-9]{0,3}$' ]] || die "公開済みのビルド番号が不正です"
    (( BUILD_NUMBER > PUBLISHED_BUILD )) || die "ビルド番号は公開済みの $PUBLISHED_BUILD より大きくしてください"
    if [[ -n "${LABEL_PRINT_SPARKLE_KEY_FILE:-}" ]]; then
      PUBLIC_KEY=$(/usr/bin/plutil -extract publicKey raw -o - "$ROOT_DIR/macos/release.json")
    else
      PUBLIC_KEY=$("$TOOL_DIR/generate_keys" --account "$SPARKLE_ACCOUNT" -p)
    fi
  else
    PUBLIC_KEY="${LABEL_PRINT_PREVIEW_PUBLIC_KEY:-}"
    UPDATE_BASE_URL="${LABEL_PRINT_PREVIEW_FEED_BASE_URL:-$UPDATE_BASE_URL}"
  fi
  [[ "$PUBLIC_KEY" =~ '^[A-Za-z0-9+/]{43}=$' ]] || die "Sparkle用公開鍵が不正です"
  SWIFT_FLAGS=(-Xswiftc -D -Xswiftc LABEL_PRINT_UPDATER -Xswiftc -F -Xswiftc "$SPARKLE_DIR"
    -Xlinker -rpath -Xlinker '@executable_path/../Frameworks')
fi

npm --prefix "$ROOT_DIR" run build -- --outDir "$WORK_DIR/WebApp"
build_slice() {
  local -a args=(--package-path "$PACKAGE_DIR" --scratch-path "$1" --triple "$2" -c release "${SWIFT_FLAGS[@]}")
  swift build "${args[@]}" >&2 || return 1
  swift build "${args[@]}" --show-bin-path
}

ARM_BIN_DIR=$(build_slice "$ARM_BUILD_DIR" arm64-apple-macosx13.0)
INTEL_BIN_DIR=$(build_slice "$INTEL_BUILD_DIR" x86_64-apple-macosx13.0)

mkdir -p "$APP_PATH/Contents/MacOS" "$APP_PATH/Contents/Resources"
APP_PLIST="$APP_PATH/Contents/Info.plist"
cp "$SOURCE_PLIST" "$APP_PLIST"
lipo -create \
  "$ARM_BIN_DIR/LabelPrintMac" \
  "$INTEL_BIN_DIR/LabelPrintMac" \
  -output "$APP_PATH/Contents/MacOS/LabelPrintMac"
cp "$ROOT_DIR/scripts/mclabel3-print-example.sh" "$APP_PATH/Contents/Resources/mclabel3-print.sh"
# Vite copies public assets into the Web build. Keep release packages out of the app bundle.
rm -rf -- "$WORK_DIR/WebApp/updates/macos"
mv "$WORK_DIR/WebApp" "$APP_PATH/Contents/Resources/WebApp"

ICON_SOURCE="$ROOT_DIR/public/favicon.svg"
ICON_WORK_DIR="$WORK_DIR/icon"
ICONSET_DIR="$ICON_WORK_DIR/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"
/usr/bin/qlmanage -t -s 1024 -o "$ICON_WORK_DIR" "$ICON_SOURCE" >/dev/null
ICON_MASTER="$ICON_WORK_DIR/$(basename "$ICON_SOURCE").png"
[[ -f "$ICON_MASTER" ]] || { print -ru2 -- "アプリアイコンを生成できませんでした"; exit 1; }

while read -r FILE_NAME PIXELS; do
  /usr/bin/sips -z "$PIXELS" "$PIXELS" "$ICON_MASTER" --out "$ICONSET_DIR/$FILE_NAME" >/dev/null
done <<'ICON_SIZES'
icon_16x16.png 16
icon_16x16@2x.png 32
icon_32x32.png 32
icon_32x32@2x.png 64
icon_128x128.png 128
icon_128x128@2x.png 256
icon_256x256.png 256
icon_256x256@2x.png 512
icon_512x512.png 512
icon_512x512@2x.png 1024
ICON_SIZES

/usr/bin/iconutil -c icns "$ICONSET_DIR" -o "$APP_PATH/Contents/Resources/AppIcon.icns"
chmod 755 "$APP_PATH/Contents/MacOS/LabelPrintMac" "$APP_PATH/Contents/Resources/mclabel3-print.sh"

if [[ "$MODE" == --local ]]; then
  ZIP_PATH="$WORK_DIR/LABEL-PRINT-mac.zip"
  /usr/bin/ditto --norsrc -c -k --keepParent "$APP_PATH" "$ZIP_PATH"
  mkdir -p "$OUTPUT_DIR"
  rm -rf -- "$OUTPUT_DIR/LABEL PRINT.app"
  mv "$APP_PATH" "$ZIP_PATH" "$OUTPUT_DIR/"
  print -r -- "未署名の配布用ZIPを作成しました: $OUTPUT_DIR/${ZIP_PATH:t}"
  exit 0
fi

/usr/bin/plutil -replace CFBundleShortVersionString -string "$APP_VERSION" "$APP_PLIST"
/usr/bin/plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$APP_PLIST"
/usr/bin/plutil -insert SUFeedURL -string "$UPDATE_BASE_URL/appcast.xml" "$APP_PLIST"
/usr/bin/plutil -insert SUPublicEDKey -string "$PUBLIC_KEY" "$APP_PLIST"
for setting in SUEnableAutomaticChecks SUAutomaticallyUpdate SUVerifyUpdateBeforeExtraction \
    SURequireSignedFeed SURequireFeedBundleIdentifier; do
  /usr/bin/plutil -insert "$setting" -bool YES "$APP_PLIST"
done
/usr/bin/plutil -insert SUAllowsPackageUpdates -bool NO "$APP_PLIST"

mkdir "$APP_PATH/Contents/Frameworks"
FRAMEWORK="$APP_PATH/Contents/Frameworks/Sparkle.framework"
/usr/bin/ditto "$SPARKLE_DIR/Sparkle.framework" "$FRAMEWORK"
# The app is not sandboxed, so Sparkle does not use these XPC services.
rm -rf -- "$FRAMEWORK/Versions/Current/XPCServices" "$FRAMEWORK/XPCServices"
SIGN_FLAGS=(--force --sign "$SIGN_IDENTITY")
[[ "$MODE" != --release ]] || SIGN_FLAGS+=(--options runtime --timestamp)
for target in "$FRAMEWORK/Versions/Current/Autoupdate" "$FRAMEWORK/Versions/Current/Updater.app" \
    "$FRAMEWORK" "$APP_PATH"; do
  /usr/bin/codesign "${SIGN_FLAGS[@]}" "$target"
done
/usr/bin/codesign --verify --deep --strict "$APP_PATH"

ARTIFACTS="$WORK_DIR/artifacts"
mkdir "$ARTIFACTS"
if [[ "$MODE" == --release ]]; then
  SUBMISSION="$WORK_DIR/notarization.zip"
  /usr/bin/ditto --norsrc -c -k --keepParent "$APP_PATH" "$SUBMISSION"
  xcrun notarytool submit "$SUBMISSION" --keychain-profile "$NOTARY_PROFILE" --wait \
    --output-format json > "$WORK_DIR/notarization.json"
  if [[ "$(/usr/bin/plutil -extract status raw -o - "$WORK_DIR/notarization.json")" != Accepted ]]; then
    /bin/cat "$WORK_DIR/notarization.json" >&2
    die "Appleの公証が承認されませんでした"
  fi
  xcrun stapler staple "$APP_PATH"
  xcrun stapler validate "$APP_PATH"
  /usr/bin/codesign --verify --deep --strict "$APP_PATH"
fi

PUBLISH_DIR="$ARTIFACTS/updates/macos"
mkdir -p "$PUBLISH_DIR"
ZIP_PATH="$PUBLISH_DIR/LABEL-PRINT-mac-$BUILD_NUMBER.zip"
/usr/bin/ditto --norsrc -c -k --keepParent "$APP_PATH" "$ZIP_PATH"
/usr/bin/ditto -x -k "$ZIP_PATH" "$WORK_DIR/verify-archive"
ARCHIVED_APP="$WORK_DIR/verify-archive/LABEL PRINT.app"
/usr/bin/codesign --verify --deep --strict "$ARCHIVED_APP"
if [[ "$MODE" == --release ]]; then
  xcrun stapler validate "$ARCHIVED_APP"
  (( $(/usr/bin/stat -f %z "$ZIP_PATH") <= 25 * 1024 * 1024 )) || die "配布ZIPがCloudflare Pagesの25 MiB上限を超えています"
  "$TOOL_DIR/generate_appcast" "${SIGN_ARGS[@]}" --maximum-deltas 0 \
    --download-url-prefix "$UPDATE_BASE_URL/" -o "$PUBLISH_DIR/appcast.xml" "$PUBLISH_DIR"
  "$TOOL_DIR/sign_update" "${SIGN_ARGS[@]}" --verify "$PUBLISH_DIR/appcast.xml"
fi

mv "$APP_PATH" "$ARTIFACTS/"
mkdir -p "${OUTPUT_DIR:h}"
# mkdir fails if another build published the same version while this one was running.
mkdir "$OUTPUT_DIR"
mv "$ARTIFACTS"/* "$OUTPUT_DIR/"
print -r -- "Mac版のビルドを作成しました: $OUTPUT_DIR"
