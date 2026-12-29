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

このMacにログイン中は、専用のLaunchAgentが5分おきにGitHubの `main` を確認します。該当コミットの `CI`（push）の成功後に、そのコミットを別フォルダに取得し、Apple Silicon・Intel両対応のMac版をビルドします。開発中のファイルは入りません。複数の変更が続いた場合は、公開直前にも最新のコミットか確認します。

Developer ID署名、Apple公証、Sparkle署名、配布ZIPの検証に通った版を [配布サイト](https://label-print.kyto.site/) に公開します。次のバージョンとビルド番号は署名済みの[公開情報](https://label-print.kyto.site/updates/macos/appcast.xml)から自動的に決まります。既存の v1.0.14 は旧URLから同じ更新情報へHTTPSで転送されます。旧版の番号付きZIPと旧URLの転送設定は維持します。

### 署名用Macの設定

- 初回配布した公証済みの `dist-macos/release-15/LABEL PRINT.app` と配布ZIP、同じDeveloper ID ApplicationとSparkleの署名鍵、Apple公証用のキーチェーンプロファイル `label-print-notary` を使います。
- このMacでXcode、Node.js、GitHub CLI、Wranglerを使用できることを確認します。GitHub CLIはCIの読み取り、Wranglerは専用Worker `kyto-label-print` の公開に使います。ログイン情報の更新や初回のキーチェーンの許可はこのMacで行います。
- インストール時は配布先の `CLOUDFLARE_ACCOUNT_ID` を指定し、`zsh scripts/install-mac-publisher.sh` を実行します。署名用Macは1台で運用します。配布処理自体を変更するときは、内容を確認し、下記の停止操作後に再インストールします。

### 状態確認と停止

```sh
root="$HOME/Library/Application Support/LabelPrintPublisher"
node "$root/auto-release.mjs" --check
tail -n 40 "$root/publish.log"
launchctl print "gui/$(id -u)/site.kyto.label-print.publisher"
```

停止する場合はビルドの終了後に `launchctl bootout "gui/$(id -u)/site.kyto.label-print.publisher"` を実行します。配布済みのアプリは引き続き公開中の更新情報を確認できます。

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
