# LABEL PRINT iPad版

既存のReact / Vite画面をSwift製のiPadアプリへ内蔵し、mC-Label3へLANまたはBluetoothで直接印刷します。初期設定は、MCL32CBIへUSB-Cで充電しながらBluetoothで印刷する構成です。iPadOS 15.4以上・iPad専用です。CSV解析、ラベル画像・PDF生成は端末内で行います。Web画面を開くための外部サーバーや、常時起動するMacは不要です。

構成は `fountain-original-regi` の「WKWebView＋Swift＋Star公式SDK」を参考にしています。レジ側のmPOP操作・サーバー接続設定は引き継ぎません。署名チームはLABEL PRINTのXcode設定で指定します。SDKは公式StarIO10 **2.14.1** に固定しています。

## iPadとUSB-Cで接続する場合

mC-Label3（MCL32CI / MCL32CBI）は、iPadとのUSB-C直接通信による印刷には対応しません。メーカーはiOSデバイスに対するUSB-C接続を充電専用としています。SDKのUSB検索を追加しても、この機種のiPad印刷には使えません。[メーカーのUSB接続手順](https://star-m.jp/products/s_print/oml/mclabel3/manual/ja/installing/connectingUSBCable.htm)

- USB-Cで充電しながらBluetooth印刷する場合は、プリンターのUSB-C機能を事前に「給電専用モード」に設定します。通信はBluetooth対応モデルMCL32CBIで行います。[メーカーの外部機器接続手順](https://star-m.jp/products/s_print/oml/mclabel3/manual/ja/installing/installingExternalDevices.htm)
- 完全に有線で印刷する代替構成は、iPadにUSB-C→Ethernetアダプターを付け、プリンターと同じ有線LANへ接続する方法です。ビルド2でLANプリンターの検索・接続確認・直接印刷に対応しました。[iPadの対応アクセサリ](https://support.apple.com/ja-jp/108894)、[SDKの対応モデル・接続方式](https://star-m.jp/products/s_print/sdk/starxpand/manual/ja/index.html)

2026-10-29、利用者がMCL32CBIを使用することを確認し、USB-C充電＋Bluetooth印刷を選択しました。ビルド4は初期接続方式をBluetoothとし、LAN版からの更新時も初回だけBluetoothへ切り替えます。保存済みのプリンターは方式ごとに保持し、その後に明示的に選んだLAN設定は再起動しても維持します。

## ビルドと実機への導入

Xcodeと、このプロジェクトのNode.js環境があるMacで実行します。

```sh
npm ci
npm run package:ipad
```

`dist-ipad/` に実機用の未署名archive、Simulator用アプリのZIP、導入手順、SHA-256付きmanifest、ビルドログができます。これらはソース管理から除外しています。未署名archiveをそのままiPadへインストールすることはできません。

Xcodeから手元のiPadへ入れる場合：

1. `npm run package:ipad -- --prepare-only` で最新画面とアイコンを組み込みます。
2. Xcodeで `ios/LabelPrint.xcodeproj` を開きます。初回は公式SDKを取得するためインターネット接続が必要です。
3. LabelPrintターゲットの「Signing & Capabilities」でAppleアカウントのTeamを選びます。Bundle IDは初期値 `jp.fountain.labelprint` です。自分のTeamで登録可能なIDに変更できます。
4. ケーブルで実iPadをMacにつなぎ、信頼設定と、必要に応じてiPadのDeveloper Modeを有効にします。
5. ビルド先に実iPadを選び、Runを押します。

無料AppleアカウントのPersonal Teamでも実機テストはできますが、プロファイルは7日で期限切れとなり再インストールが必要です。長期運用・TestFlight等の配布方式は別途決めます。App Store ConnectへのアップロードやApple側の登録は、このビルド処理では行いません。

## USB-C充電＋Bluetooth接続と印刷（ビルド4の標準構成）

利用者に確認済みのBluetooth対応モデル **MCL32CBI** を使用します。MCL32CIはBluetoothに対応しません。

```text
iPad ── USB-Cケーブル ── mC-Label3（充電）
iPad ┄┄ Bluetooth ┄┄┄┄ mC-Label3（印刷データ）
```

1. プリンターへ用紙をセットし、電源を入れます。
2. iPadの「設定」→「Bluetooth」でmC-Label3とペアリングします。他の端末がプリンターを使用中なら接続を解放します。
3. メーカーのStar Quick Setup Utility、または本体の操作で、プリンターのUSB-C機能を**「給電専用モード」**へ設定します。LABEL PRINTからプリンターのUSB-C設定を変更する処理は行いません。[メーカーの切替手順](https://star-m.jp/products/s_print/oml/mclabel3/manual/ja/settings/switchUSB-C.htm)
4. USB-CケーブルでiPadとプリンターをつなぎ、iPadが充電されることを確認します。
5. LABEL PRINTを起動し、Bluetoothの利用を許可します。接続方式は「Bluetooth（USB-Cは充電）」を使います。
6. 画面上部の「検索」でmC-Label3を探し、使用する1台を選択します。選択はこのiPadに保存されます。
7. 「接続確認」でカバー・用紙・エラー状態を確認します。この操作では紙を印刷しません。
8. 「CSVファイルを選択」でCSVを開き、印字幅（15〜72mm）・内容・枚数を確認します。
9. 最初は1商品・1枚だけを選んで「mC-Label3で印刷」を押します。印刷中はアプリを開いたままにします。
10. 実寸、余白、カット位置、日本語、バーコードの読取りを確認してから複数枚へ進みます。

本体で給電専用モードへ切り替える場合は、カバーを開けて多機能ボタンを5秒以上押し、POWER LEDが赤点滅したら放してカバーを閉じます。多機能ボタンを押して青の速い点滅（給電専用）を選び、1秒間長押しして保存します。LEDが通常表示へ戻ったら完了です。ファームウェアVer1.1以前は給電専用モードに非対応のため、メーカー手順に従い更新が必要です。MacでUSB通信を再び使う際は、USB-C機能を通信可能な設定へ戻します。

PDFをZIPにまとめた後の「PDF ZIPを保存」や、プレビューの「表示中のPDFを保存」はiPadの共有画面を開きます。「ファイルに保存」などで保存先を選べます。

## 有線LAN接続と印刷（ビルド2）

配線は次の構成にします。ルーターのDHCPを使い、iPadとプリンターを同じLANへ接続します。

```text
iPad → USB-C／LANアダプター → LANケーブル → ルーター／LANハブ
mC-Label3 → LANケーブル → 同じルーター／LANハブ
```

1. mC-Label3へ用紙をセットして電源を入れ、上記のLAN配線を行います。
2. iPadの「設定」でEthernet接続とIPアドレスが表示されることを確認します。有線だけで動作を確認したい場合は、iPadのWi-FiをOFFにしてから接続確認します。アプリのLANモード自体はWi-Fi経由のLANも利用でき、ケーブル接続や経路を強制する機能ではありません。
3. LABEL PRINTの接続方式を「有線LAN（USB-C→LANアダプター）」へ切り替えます。ビルド4の初期選択はBluetoothです。
4. 「検索」を押し、初回のローカルネットワーク利用を許可します。拒否した場合はiPadの設定でLABEL PRINTのローカルネットワーク利用を許可します。
5. 検索されたmC-Label3を選び、「接続確認」を押します。検索結果には取得できる場合にIPアドレスを表示し、印刷先の識別子をこのiPadへ保存します。
6. CSVを読み込み、最初は1商品・1枚で印刷します。実寸・カット位置・バーコードの読取りを確認してから複数枚へ進みます。

LANとBluetoothの印刷先は別々に保存します。接続方式を変更すると接続確認をやり直します。印刷ジョブは準備開始時の方式と印刷先を保持し、送信後の自動再送やBluetoothへの自動切替は行いません。

接続できない場合は、ケーブル、プリンターの電源、同じネットワークへの接続、IPアドレス、アプリのローカルネットワーク利用許可を確認してください。iPadとプリンターが別のネットワークや隔離されたポートにある場合、検索・通信できないことがあります。

## 印刷処理

- Web側で既存のラベルを8ドット/mmの白黒PNGへ変換し、商品ごとに1画像と印刷枚数をSwiftへ渡します。画面のスクリーンショットやJPEGは使いません。
- 全画像の寸法・容量・枚数を検証して一時保存してから送信を開始します。SDKには画像と同じドット幅を指定し、誤差拡散をOFFにします。Mac向けPDF/CUPSの変換は使いません。
- 選択したLANまたはBluetoothの識別子へ接続し、mC-Label3であることとプリンター状態を確認します。暗黙の他インターフェイスへの切替は無効です。
- ラベルごとに画像と部分カットのコマンドを送信し、確認できた送信枚数を表示します。用紙の種類・プリンター設定によるカットや余白の差は実機確認が必要です。
- 印刷中の二重操作と、同じジョブの再commitを防ぎます。送信エラー時は自動再送しません。送信済み枚数と結果不明の可能性を表示するため、現物を確認して残りだけ再選択します。
- 印刷後はSDK接続を閉じ、一時画像を削除します。アプリの自動スリープ防止は印刷処理中だけ有効です。
- メーカーSDKの診断情報アップロードは無効化しています。印刷先の端末内保存にはUserDefaultsを使い、Privacy Manifestへ使用理由CA92.1を宣言しています。

アプリの画面は固定オリジン `labelprint://app/` の同梱ファイルだけを表示します。機器操作の連携はそのメインフレームからだけ許可します。Web版・Mac版の既存印刷経路は維持します。

## 確認できる範囲

```sh
npm test
npm run test:ipad-connection
npm run package:ipad -- --simulator-only
```

Simulatorはアプリの起動・画面・CSV・PDF処理を検証するためのものです。Bluetoothペアリング、プリンター接続、用紙への印刷、バーコードの実読取りは実iPadとmC-Label3で確認します。署名・インストール・実印刷を終えるまでは実機動作確認済みとして扱いません。

App StoreでMFiプリンターと通信するアプリを配布する際は、メーカーのMFiアプリ認証手続きも確認します。

公式資料：[Star SDK導入条件](https://github.com/star-micronics/StarXpand-SDK-iOS/tree/2.14.1)、[対応モデル](https://star-m.jp/products/s_print/sdk/starxpand/manual/ja/index.html)、[mC-Label3仕様](https://star-m.jp/products/s_print/mc-label3/index.html)、[Personal Teamの制限](https://developer.apple.com/help/account/basics/about-your-developer-account/)。

## 初回の確認記録（2026-10-29・ビルド1）

- `fountain-original-regi` の構成を読み取り、WKWebView・Swift・Star SDKの分担と署名設定を確認しました。レジ側のファイルは変更していません。
- Web側の自動テスト202件、Webビルド、iPad実機向け未署名archive・Simulatorアプリのビルドが成功しました。
- ネイティブXCTestはビルド後、Simulatorのテストサービス起動待ちで完走していません。初回の待機後に中断し、再試行も120秒で打ち切っています。ネイティブテストの成功として数えていません。
- Playwrightで820×1180・1180×820・1440×1000の表示、CSV読込み、テスト用の印刷連携、ZIP/PDF共有連携を確認しました。アプリのコンソールエラーはありません。プリンター・iPad共有画面はこのブラウザーテストでは代替応答を使っています。
- 接続中のiPad（A16）／iPadOS 27.0.1向けの署名付きビルドとインストールが成功しました。端末ロック解除後、実機でのアプリ起動にも成功しました。画面操作・Bluetooth接続・印刷は引き続き実機で確認します。
- Personal Teamの開発用プロファイルは2026-11-05 14:46（日本時間）まで有効です。アプリを開き、Bluetoothの許可・プリンター検索・接続確認・1枚のテスト印刷へ進みます。
- 最低OSは、設定ダイアログが使用するHTML dialogに合わせて15.4にしています。[WebKitの対応情報](https://webkit.org/blog/12445/new-webkit-features-in-safari-15-4/)

### 有線LAN対応の確認（ビルド2）

Web側の自動テスト204件と、接続方式の初期値・保存・LANとBluetoothの印刷先の分離・印刷ジョブの接続先保持に関するSwiftテスト9項目が成功しました。SwiftテストはSimulatorを使わず実行しています。LANの初期選択、方式変更時の接続確認リセット、印刷先の復元と、CSV・PDFの画面テストも成功しています。画面テストの接続・印刷応答はテスト用です。LANの実通信と用紙への印刷は、LANアダプターとプリンターを接続した実iPadで確認します。

ビルド2の署名付きアプリを実iPad（A16）へ更新しました。起動要求は端末ロックによって拒否されたため、ロック解除後にLABEL PRINTを開いてLANの検索・接続確認へ進んでください。実機でのLAN接続・印刷は未確認です。

## Mac版の印刷方法との照合（ビルド3）

2026-10-29、Mac版のソース、使用中のStar MCL32キューのPPDと印刷オプションを確認し、iPadの印字条件を合わせました。Macのシステム設定やプリンター設定は変更していません。

| 項目 | Mac版で確認した条件 | iPad版 |
| --- | --- | --- |
| ラベル画像 | 共通描画から8ドット/mmの白黒画像へ変換 | 同じ描画処理を使用 |
| PDF寸法 | CUPSの203dpiに合わせてPDF寸法だけ補正 | 補正せず、1画像ピクセルを1ドットとして送信 |
| 白黒処理 | 閾値128・Monochrome | 閾値128・誤差拡散OFF |
| 印刷速度 | ジョブごとにPrintSpeed=2Low | Macドライバーと同じ低速コマンド |
| 印字濃度 | Standard（3ZERO） | 同じ標準濃度コマンド |
| カット | 1ページ1ジョブの文書末尾でPartial Cut | 1枚ごとに部分カット |
| 先頭余白 | TopMargin=3mm | 3mmを明示 |
| 用紙 | 可変長、ブラックマーク無効 | 可変長、ギャップ・ブラックマーク制御を無効 |
| 用紙保持 | TakenSensorHoldPrint=Enable | 保持を有効化し、ラベルが残っていれば取り除きを待機 |
| 最大印字幅 | 72mm（576ドット） | 15〜72mmを検証し、拡大縮小せず送信 |

80mmは用紙の幅で、印字領域の上限は72mmです。iPadの入力チェックもこの上限に修正しました。ラベルを取り除けない状態が続いた場合や、待機中に接続が切れた場合は、次のラベルを送信せず停止します。送信後の不確かな結果に対する自動再送は行いません。

### 紙を出さない比較検証

- Macの実際の`rastertostarm`へ一時的なCUPSラスタを入力し、出力を一時ファイルへ保存しました。印刷キューへジョブは送信していません。
- 低速と高速の出力を比較すると、速度の指示だけが変わることを確認しました。標準濃度＋低速の指示（`1b 1e 64 33 1b 1e 72 32`）をiPadにも使用しています。プリンターの永続設定を書き換える処理は追加していません。
- 同じ比較用商品から生成したMac用直接印刷PDFの内蔵画像と、iPad向けPNGは464×378ピクセルで全画素が一致しました。PDFの203dpi補正寸法も一致し、独立したZXingでCODE128を元の`9356249855286`へ読み戻せました。
- ラベル取り除き待ちのSwiftテストでは、取り除かれるまで次の送信へ進まないこと、待機上限と接続エラーで送信を止めることを確認しています。

Web側の自動テスト204件、Macドライバー出力との比較を含むSwiftテスト13項目、実機向け・Simulator向けのビルドが成功しました。署名も検証し、接続中のiPadへビルド3がインストールされていることを確認しています。起動要求は端末ロックによって拒否されたため、ロック解除後にLABEL PRINTを開いてください。

実際のLAN通信、用紙への印字、カット位置・濃度・読み取り品質は実iPadとプリンターで確認します。

参考：[Star SDKの用紙保持制御](https://star-m.jp/products/s_print/sdk/starxpand/manual/ja/ios-swift-api-reference/star-xpand-command/document-builder/setting-hold-print.html)、[生データ追加API](https://star-m.jp/products/s_print/sdk/starxpand/manual/ja/ios-swift-api-reference/star-xpand-command/document-builder/add-raw.html)、[印刷時のエラーと結果不明の条件](https://star-m.jp/products/s_print/sdk/starxpand/manual/ja/ios-swift-api-reference/star-printer/print-async.html)。

## USB-C充電＋Bluetooth構成の確認（ビルド4）

- 使用機種MCL32CBIと、USB-C充電＋Bluetooth印刷の選択を利用者に確認しました。初期接続方式をBluetoothに変更し、LAN版から更新した際も初回だけBluetoothへ切り替えます。方式ごとの保存済みプリンターと、その後に選んだLAN設定は保持します。
- 接続設定画面にUSB-Cを給電専用にする案内を追加しました。Mac版に合わせた画像・速度・濃度・余白・部分カット・用紙保持の条件は維持しています。
- Web側の自動テスト204件と、Macドライバー出力との比較を含むSwiftテスト18項目が成功しました。縦820×1180・横1180×820の画面で、Bluetoothの初期選択、給電専用の案内、検索・選択・接続確認・CSVから2枚の送信連携、方式変更後の再確認を検証しました。画面テストはプリンター応答を代替しており、実印刷ではありません。コンソールエラーと画面全体の横はみ出しはありません。
- 実機向け・Simulator向けビルド、開発用署名の検証が成功しました。利用者が現在iPadをMacへ接続できないため、ビルド4の実機への更新は行っていません。次回の接続時に更新します。
- 充電、Bluetoothペアリング、プリンター接続、実際の用紙への印字とバーコードの読取りは未確認です。まず1商品・1枚で確認します。
