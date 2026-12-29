# LABEL PRINT.app - macOS初回セットアップ

`LABEL PRINT.app`は、Web版と同じCSV読込・ラベル編集・プレビュー・PDF作成画面と、mC-Label3への印刷処理を1つにまとめた一体型Macアプリです。ブラウザやmacOSショートカットは使用しません。

「mC-Label3で印刷」を押すと、アプリ内でページ別PDFと実寸情報をZIPにしてDownloadsへ保存します。ZIPとmanifestを検証して展開し、各ページを別々のCUPSジョブとして接続・登録済みのmC-Label3へ直接送ります。

この設定は、直接印刷を使うMacごとに一度だけ必要です。CSV、PDF、印刷履歴を外部サーバーへ送信・保存することはありません。

## 1. mC-Label3を登録する

1. Star公式の[mC-Label3 ドライバーインストール手順](https://star-m.jp/products/s_print/oml/mclabel3/manual/ja/settings/driverInstall.htm)に従い、macOS用CUPSドライバーをインストールします。
2. macOSへmC-Label3を追加します。AirPrintや汎用ドライバーではなく、StarのmC-Label3用ドライバーで登録してください。
3. 使用するロール紙をセットし、紙幅ガイドとメディア設定を用紙に合わせます。

ターミナルで次を実行します。

```sh
lpstat -e
lpoptions -p "プリンター名" -l
```

アプリには`lpstat -e`で表示される登録済みプリンターが一覧表示されます。使用するmC-Label3のオプションに`Custom.WIDTHxHEIGHT`があることを確認します。

## 2. Macアプリを入れる

1. [LABEL PRINT のMac版配布ページ](https://label-print.kyto.site/)から最新版の `LABEL-PRINT-mac-ビルド番号.zip` をダウンロードし、展開します。macOS 13以降のApple Silicon MacとIntel Macの両方に対応します。
2. `LABEL PRINT.app`を「アプリケーション」へ移動します。
3. アプリを一度開きます。
4. Downloadsへのアクセスを求められた場合は許可します。

既に `LABEL PRINT.app` を使っているMacでは、アプリを終了してから、新しい配布版で置き換えます。更新対応版は起動中にバックグラウンドで更新を確認・ダウンロードし、終了時に適用します。手動で確認する場合は、メニューバーの「LABEL PRINT」>「アップデートを確認…」を選びます。インストール先によってはmacOSから管理者の承認を求められます。

旧配布版やローカル確認用の無署名ビルドで、未確認の開発元という警告が出た場合は、配布元を確認した上で、アプリを閉じて「システム設定」>「プライバシーとセキュリティ」>「このまま開く」を選択します。

## 3. LABEL PRINT.appから印刷する

1. `LABEL PRINT.app`を開きます。
2. アプリ上部の「印刷先プリンター」で使用するmC-Label3を選択します。選択したCUPSキュー名はそのMacに保存され、次回起動時にも使用されます。「自動検出」を選んだ場合だけ、名前に`MCL32`を含むキューが1台であることを確認します。
3. アプリ内でCSV、用紙幅、バーコード列、印刷対象を確認します。
4. 「mC-Label3で印刷」を押します。
5. `OK:Nページを個別の用紙サイズで受け付けました`というダイアログが表示され、印刷されることを確認します。

`OK:`はCUPSが印刷ジョブを受け付けたことを示し、用紙への物理印刷完了は保証しません。

## Mac版の自動配布

GitHub Actions の [CI](../.github/workflows/ci.yml) が `main` への push を検知します。テストとWeb版ビルドが成功すると、GitHub ホストの macOS ランナーで Apple Silicon・Intel 両対応のアプリを作成します。プルリクエストでは配布ジョブは動きません。

公開中の署名付き[更新情報](https://label-print.kyto.site/updates/macos/appcast.xml)を検証し、バージョン末尾とビルド番号を1ずつ増やします。Developer ID署名、Apple公証、Sparkle署名、ZIPの検証後に専用のCloudflare Workerへ公開します。公開直前に main が進んでいた場合は古いビルドを公開しません。既存の v1.0.14 は旧URLから新しい更新情報へ転送されます。旧URLの転送設定と番号付きZIPを保持してください。

### 初回設定

署名に使ったMacに公証済みの初回配布版がある場合は、プロジェクト内で次のコマンドを実行します。配布先と登録内容を確認してから、画面の案内に従います。

```sh
zsh scripts/register-mac-secrets.zsh
```

初回配布時の署名鍵のみを対象に、GitHub CLIで配布環境に登録します。Macのキーチェーンでアクセス確認が出たら対象を確認して許可します。[Apple Account](https://account.apple.com/)のアプリ用パスワードと[Cloudflare APIトークン](https://dash.cloudflare.com/profile/api-tokens)は手元で入力します。設定後に最新のmainの配布を1回開始します。通常のpush時には再登録は不要です。

GitHub の Settings → Environments → `mac-release` で、配布を `main` ブランチだけに制限し、以下を設定します。署名鍵を扱えるため、main とワークフローを変更できる権限は信頼できる管理者に限ります。

| 名前 | 内容 |
| --- | --- |
| `DEVELOPER_ID_P12` | 初回配布と同じ Developer ID Application の秘密鍵付き証明書（パスワード保護したp12のBase64） |
| `DEVELOPER_ID_PASSWORD` | p12の書き出し時に設定したパスワード |
| `SPARKLE_PRIVATE_KEY` | 初回配布版と同じSparkle鍵を `generate_keys --account jp.fountain.labelprint -x` で書き出した内容 |
| `APPLE_ID` | Apple Developerに登録したメールアドレス |
| `APPLE_APP_PASSWORD` | Apple公証専用のアプリ用パスワード |
| `CLOUDFLARE_API_TOKEN` | 配布先アカウントでWorkers Scriptsの編集に使えるトークン |
| `CLOUDFLARE_ACCOUNT_ID` | 配布先のアカウントID。この項目だけ Environment variable に登録 |

`macos/release.json` には配布済みアプリの公開鍵・チームID・バンドルIDだけを記録します。秘密鍵やパスワードはリポジトリに含めません。秘密情報が足りない場合、CIは動作確認用のアプリをビルドし、公開前にエラーで停止します。署名・公証に失敗した場合も公開を中止します。

### 公開の確認

GitHubの Actions → CI → Mac release でログを確認できます。設定を直した場合は最新の main の実行で「Re-run failed jobs」を選びます。手動で配布を始める場合は「Run workflow」で main を指定します。手動の再実行も公開済みの版から次の番号を採番するため、正常公開済みのジョブは再実行しないでください。

[配布ページ](https://label-print.kyto.site/)でバージョンを確認できます。インストール済みのMacで「LABEL PRINT」→「アップデートを確認…」を選び、更新後に印刷先の設定が引き継がれることを確認します。

自動更新なしのローカル確認用ビルドは、従来どおり次のコマンドで作れます。

```sh
zsh scripts/build-label-print-mac-app.sh
```

ローカル確認用の出力は `dist-macos/LABEL-PRINT-mac.zip` です。

## エラー別の対処

| アプリ画面の表示 | 対処 |
| --- | --- |
| `印刷ジョブが不正です` | アプリを終了して開き直し、もう一度「mC-Label3で印刷」を押します。|
| `ERROR:印刷ZIPが見つかりません` | ZIPがDownloadsへ保存されたか、Downloadsへのアプリアクセスを確認します。|
| `ERROR:mC-Label3が見つかりません` | Star CUPSドライバーとプリンター登録を確認し、アプリ上部で印刷先を選択します。|
| `ERROR:mC-Label3が複数存在します` | アプリ上部で使用するプリンターを明示的に選択します。|
| `ERROR:保存したプリンターが見つかりません` | macOSへの登録状態を確認し、アプリ上部で印刷先を選び直します。|
| `ERROR:Custom PageSize非対応です` | AirPrintや汎用ドライバーではなく、StarのmC-Label3用ドライバーで登録します。|
| `ERROR:Nページ目のlp印刷失敗` | それ以前のページは送信済みの可能性があります。キューを確認してから再印刷し、重複印刷を避けます。|

アプリはZIP名、UUID、PDF名、ページ番号、幅、高さを固定形式で検証します。`eval`、自動拡大縮小、`fit-to-page`、`lp -n`は使用しません。
