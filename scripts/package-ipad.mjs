import fs from "node:fs";
import path from "node:path";
import os from "node:os";
import { fileURLToPath } from "node:url";
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const args = process.argv.slice(2);
if (args.some((arg) => !["--simulator-only", "--prepare-only"].includes(arg))) {
  throw new Error("使い方: npm run package:ipad -- [--simulator-only | --prepare-only]");
}
if (process.platform !== "darwin") throw new Error("iPadのビルドにはXcodeのあるMacが必要です。");
const output = path.join(root, "dist-ipad");
fs.mkdirSync(output, { recursive: true });
const log = path.join(output, "build.log");
fs.writeFileSync(log, "");
function run(command, argv) {
  const result = spawnSync(command, argv, { cwd: root, encoding: "utf8", maxBuffer: 32 * 1024 * 1024 });
  fs.appendFileSync(log, `${command} ${argv.join(" ")}\n${result.stdout ?? ""}${result.stderr ?? ""}\n`);
  if (result.error || result.status !== 0) {
    throw new Error(`${command}に失敗しました。${log}\n${(result.stderr || result.stdout || result.error?.message || "").split("\n").slice(-30).join("\n")}`);
  }
  return result.stdout;
}
console.log("iPadアプリへ画面とアイコンを組み込みます。");
run("npm", ["run", "build"]);
const web = path.join(root, "ios/LabelPrint/Web");
fs.rmSync(web, { recursive: true, force: true });
fs.cpSync(path.join(root, "dist"), web, { recursive: true });
run("/usr/bin/swift", ["-module-cache-path", path.join(os.tmpdir(), "label-print-icon-cache"),
  "scripts/generate-ipad-icon.swift", "ios/LabelPrint/Assets.xcassets/AppIcon.appiconset/AppIcon.png"]);
if (args.includes("--prepare-only")) { console.log("Xcodeプロジェクトの準備が完了しました。"); process.exit(0); }
const version = JSON.parse(fs.readFileSync(path.join(root, "package.json"), "utf8")).version;
const buildNumbers = new Set([...fs.readFileSync(path.join(root, "ios/LabelPrint.xcodeproj/project.pbxproj"), "utf8")
  .matchAll(/"?CURRENT_PROJECT_VERSION"?\s*=\s*"?(\d+)"?;/g)].map((match) => match[1]));
if (buildNumbers.size !== 1) throw new Error("Xcodeのビルド番号を統一してください。");
const buildNumber = [...buildNumbers][0];
const shared = ["-project", "ios/LabelPrint.xcodeproj", "-scheme", "LabelPrint", "-configuration", "Release", "-quiet",
  "-clonedSourcePackagesDirPath", path.join(os.tmpdir(), "label-print-ios-packages"),
  "-onlyUsePackageVersionsFromResolvedFile",
  `MARKETING_VERSION=${version}`, "CODE_SIGNING_ALLOWED=NO"];
const products = [];
function check(app, platform) {
  const info = JSON.parse(run("/usr/bin/plutil", ["-convert", "json", "-o", "-", path.join(app, "Info.plist")]));
  if (info.UIDeviceFamily?.join(",") !== "2" || info.CFBundleSupportedPlatforms?.[0] !== platform
    || info.CFBundleVersion !== buildNumber
    || info.CFBundleIdentifier !== "jp.fountain.labelprint" || !info.NSBluetoothAlwaysUsageDescription
    || !info.NSLocalNetworkUsageDescription
    || !info.UISupportedExternalAccessoryProtocols?.includes("jp.star-m.starpro")) throw new Error("iPad・LAN・Bluetooth設定を検証できませんでした。");
  for (const resource of ["Web/index.html", "Assets.car", "PrivacyInfo.xcprivacy"]) {
    if (!fs.existsSync(path.join(app, resource))) throw new Error(`同梱ファイルがありません: ${resource}`);
  }
}
function zip(input, name) {
  const file = path.join(output, name);
  run("/usr/bin/ditto", ["-c", "-k", "--norsrc", "--keepParent", input, file]);
  products.push({ file: name, sha256: createHash("sha256").update(fs.readFileSync(file)).digest("hex") });
}
if (!args.includes("--simulator-only")) {
  console.log("実機用アプリをビルドします（未署名）。");
  const archive = path.join(output, "LabelPrint.xcarchive");
  fs.rmSync(archive, { recursive: true, force: true });
  run("/usr/bin/xcodebuild", [...shared, "-sdk", "iphoneos", "-destination", "generic/platform=iOS",
    "-derivedDataPath", path.join(os.tmpdir(), "label-print-ios-device"), "-archivePath", archive, "archive"]);
  check(path.join(archive, "Products/Applications/LabelPrint.app"), "iPhoneOS");
  zip(archive, "LABEL-PRINT-iPad-unsigned.xcarchive.zip");
}
console.log("シミュレーター用アプリをビルドします。");
const simulatorBuild = path.join(os.tmpdir(), "label-print-ios-simulator");
run("/usr/bin/xcodebuild", [...shared, "-sdk", "iphonesimulator", "-destination", "generic/platform=iOS Simulator",
  "-derivedDataPath", simulatorBuild, "build"]);
const simulator = path.join(simulatorBuild, "Build/Products/Release-iphonesimulator/LabelPrint.app");
check(simulator, "iPhoneSimulator");
zip(simulator, "LABEL-PRINT-iPad-simulator.zip");
fs.copyFileSync(path.join(root, "ios/README.md"), path.join(output, "iPad導入手順.md"));
fs.writeFileSync(path.join(output, "manifest.json"), JSON.stringify({ version, buildNumber, sdk: "StarIO10 2.14.1", signed: false, products }, null, 2));
console.log(`iPadパッケージを作成しました: ${output}`);
