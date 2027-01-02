<div align="center">

<img src="assets/brand/flutify_logo_1024.png" width="112" alt="Flutify" />

# Flutify

[简体中文](README.md) · [繁體中文](README.zh-Hant.md) · [English](README.en.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md) · [فارسی](README.fa.md)

**Flutter + Rust（`flutify_core`）** で作られた、クロスプラットフォームの Spotify サードパーティクライアント · Windows (x64 / ARM64) · Android · macOS · iOS · Linux

[ダウンロード](https://github.com/is-hp-is-mad/Flutify/releases)

[![正式版](https://img.shields.io/github/v/release/is-hp-is-mad/Flutify?label=%E6%AD%A3%E5%BC%8F%E7%89%88&color=2ea44f&cacheSeconds=300)](https://github.com/is-hp-is-mad/Flutify/releases/latest)
[![ベータ版](https://img.shields.io/github/v/release/is-hp-is-mad/Flutify?include_prereleases&sort=date&filter=*-beta&label=Beta&color=1f6feb&cacheSeconds=300)](https://github.com/is-hp-is-mad/Flutify/releases)
[![セルフテスト版](https://img.shields.io/github/v/release/is-hp-is-mad/Flutify?include_prereleases&sort=date&filter=*-selftest&label=Self-Test&color=d97706&cacheSeconds=300)](https://github.com/is-hp-is-mad/Flutify/releases)

</div>

---

## ✨ 主な機能

### 🎧 再生とライブラリ
- **一度のログインですぐ使える**：アプリ内の Spotify 公式ログインページで一度ログインすれば、セッションとトークンは自動で維持されます。ホーム、ディスカバリー（WatchFeed）、検索、プレイリスト、アルバム、アーティスト、ポッドキャストの番組とエピソード、Canvas の動くカバーに対応しています
- **ダウンロードしながらの全曲再生**：Widevine（Windows WebView2 / Android Media3 / Linux Chrome）、FairPlay（macOS / iOS）、プロトコルによるストリーミング復号に対応。ファイルのラウドネス情報に基づく音量の自動均一化（ReplayGain）、曲間のフェード、再起動後の続きからの再生にも対応しています
- **2 層の再生待ちリスト**：「次に再生される曲（手動で追加した曲）」と「プレイリスト / アルバムからの続き（コンテキスト）」の 2 層に加え、シャッフル、リストのリピート、1曲リピートに対応しています
- **複数アカウントのプレイリストバックアップ**：複数の Spotify アカウントを登録し、お気に入りの曲と保存済みのプレイリストをアカウントごとに個別にバックアップできます。ファイルへの書き込みはアトミックに行われ、一部の項目だけを選んで現在のアカウントに取り込み、統合することもできます。バックアップのたびに、ログインせずにプレイリストが公開かどうかを確認して表示し、公開のものは ID で、非公開のものは保存済みの曲から取り込みます

### 📝 歌詞
- **複数ソースの歌詞と訳詞の同期**：公式の同期歌詞を優先して取得し、ない場合は [LRCLIB](https://lrclib.net) から自動で補完します。QQ Music / NetEase Music のコミュニティ訳詞を任意で有効にすると、タイムラインに合わせて正確に表示されます。語句単位の簡体字・繁体字変換にも対応しています
- **没入表示とデスクトップ連携**：Apple 風の流れる背景と 1 行ずつ焦点が移るアニメーション、デスクトップの没入型歌詞（`F11`）、Windows のタスクバーに埋め込まれるタスクバー歌詞
- **スーパー歌詞**：画面全体に歌詞だけを表示します。スタイルは調整でき、他のディスプレイや Xiaomi スマートフォンの背面ディスプレイにも同時に表示できます（`Shift+F11`、[説明](docs/SUPER_LYRICS.md)を参照）

### 📡 Spotify Connect
- **双方向の操作と受信側機能**：Dealer WebSocket と `connect-state/v1` プロトコルに基づき、同じアカウントの他のデバイスを操作できるほか、このデバイスを他のデバイスから検出・操作できる再生先として登録できます。再生状態と再生位置は双方向に同期されます
- **デバイス名の変更**：Connect に表示されるこのデバイスの名前を設定で変更できます

### 🎨 外観・操作・ネットワーク
- **マテリアルとテーマ**：MD3E（Material 3 Expressive）とソフトライトガラス（Hyper Glass）の 2 種類のマテリアルから選べ、ダーク / ライトおよびピュアブラックの背景に対応。アクセントカラーはアルバムアートに自動で合わせられます
- **レスポンシブ表示とショートカット**：デスクトップでは 3 カラム表示、ウィンドウを狭くするとモバイル向けのフローティングボトムバーに自動で切り替わります。システムのメディアコントロール（SMTC / MPRIS / MediaSession / ロック画面）、アプリ内ショートカット、カスタムのグローバルショートカットに対応しています
- **ネットワーク経路とキャッシュ管理**：システムプロキシ / 手動の HTTP プロキシ、タスクごとに分離された Rust の HTTP/2 接続プール、任意で使える `FlutifyPS` HTTPS リバースプロキシ（「Spotify ゲートウェイ」）と、ネットワークの出口の国・地域に応じた自動切り替えに対応。デスクトップでは、音声・カバー・歌詞のキャッシュを別々のフォルダーに移動でき、上限に応じて自動で整理されます
- **アプリ内アップデート**：`self-test` / `beta` / `release` チャンネルの更新を確認してインストールできます

---

## 🏗️ アーキテクチャ

Flutify は **Flutter のプレゼンテーション層 + 凝集度の高いドメインサービスポート + Rust コアバックエンド** の階層構造を採用しています（依存の方向と規約は [CODE_STANDARDS.md](docs/CODE_STANDARDS.md) を参照）：

| レイヤー | ディレクトリ | 役割 |
|---|---|---|
| **組み立て・起動層** | `lib/app/`、`lib/bootstrap/` | コンポジションルートがすべての状態を生成して機能間の連携をつなぎ、起動時に本番用またはセルフテスト用のサービスを構築 |
| **UI・状態層** | `lib/ui/`、`lib/providers/`、`lib/theme/`、`lib/l10n/` | レスポンシブな画面、テーマ / ガラスの描画、画面の文言、再生 / ライブラリ / Connect の状態の統括 |
| **サービス・ポート層** | `lib/services/` | ストレージ（`storage/`）、再生制御（`playback/`）、バックアップ（`backup/`）、EME ループバックホストページ（`eme/`）、Connect、歌詞などを独立したモジュールに分離 |
| **Rust コア層** | `rust/flutify_core/` | `flutter_rust_bridge` を通じて、統一された HTTP/2 クライアントとリクエスト単位のプロキシ分離、セッション / TOTP トークンの single-flight 更新、AP プロトコル（DH/Shannon/Mercury/AudioKey）、分割並行ダウンロード、Protobuf/Pathfinder/WatchFeed/LRC/OpenCC のエンコード・デコード、キャッシュ / バックアップのアトミックなファイル操作を提供 |

---

## 📦 インストール

[Releases](https://github.com/is-hp-is-mad/Flutify/releases) からお使いのプラットフォーム向けのパッケージをダウンロードしてください：

| プラットフォーム | インストーラー / アーカイブ | 説明 |
|---|---|---|
| **Windows x64** | `*-windows-x64-setup.exe` または `*-windows-x64.zip` | インストール版、または展開するだけで使えるポータブル版。MSVC ランタイムを同梱しています。再生には WebView2 ランタイムが必要です（Windows 11 には標準で入っています） |
| **Windows ARM64** | `*-windows-arm64-setup.exe` または `*-windows-arm64.zip` | ネイティブ ARM64 のインストール版またはポータブル版 |
| **Android** | `*-android-arm64-v8a.apk` | ほとんどのスマートフォンはこちら。アーキテクチャがわからない場合は `*-android-universal.apk` を選べます |
| **Android TV** | `*-android-armeabi-v7a.apk` | Android 6 以降。リモコン向けの専用画面があり、スマホでコードを読み取ってログインできます。詳しくは [Android TV の説明](docs/ANDROID_TV.md)（中国語） |
| **macOS** | `*-macos.zip` | FairPlay EME での再生に対応。Developer ID 署名と Apple の公証は受けていません。詳しくは [macOS の説明](docs/MACOS.md)を参照 |
| **iOS 15 以降** | `*-ios-unsigned.ipa` | 未署名のため、自分の Apple アカウントで署名してからインストールします。実機での検証はまだ十分ではありません。詳しくは [iOS の説明](docs/IOS.md)を参照 |
| **Linux** | `*-linux-x64.deb` または `*-linux-x64.tar.gz` | Debian/Ubuntu では `.deb` を使います（`sudo apt install ./Flutify-*-linux-x64.deb`）。実行には `libmpv` が必要で、全曲再生にはシステムの Chrome/Chromium（Widevine を含むもの）を使用します。詳しくは [Linux の説明](docs/LINUX.md)を参照 |

**HarmonyOS（テスト対応、API 17+）**：HarmonyOS は現在テスト対応の段階で、動作しない可能性があります。Releases では HarmonyOS 用パッケージを配布していないため、ご自身でビルドし、ご自身で署名してからインストールする必要があります。手順は [HarmonyOS の説明](docs/HARMONYOS.md)を参照してください。

### クイックスタート
1. 初めて起動したら「設定 → ログイン」を開き、表示される Spotify 公式ログインページでログインします。
2. 現在のネットワークから Spotify に直接接続できない場合は、「設定 → ネットワーク」でシステムプロキシまたは手動の HTTP プロキシを設定するか、「Spotify ゲートウェイ」をオンにして地域の自動検出と組み合わせて使います（`https://cloudflare.com/cdn-cgi/trace` で出口の国・地域を判定します）。
3. デスクトップでは、「設定 → ストレージとバックアップ」で音声・カバー・歌詞のキャッシュフォルダーを個別に変更できます（変更時に既存のキャッシュを自動で移動できます）。

---

## 🌐 任意のセルフホストサービス

[FlutifyPS](https://github.com/is-hp-is-mad/FlutifyPS) は、Flutify 用に任意で自分で設置できる HTTPS リバースプロキシです。Spotify API、メディアのダウンロード、Connect の接続をカバーします。現在のネットワークから Spotify に直接アクセスできる場合、設置する必要はありません。

> [!WARNING]
> **Cloudflare をリバースプロキシとして使うと、Spotify アカウントが停止される確率が極めて高いことがわかっています。リバースプロキシの利用は慎重に行ってください。**

設置方法は [FlutifyPS の設置と接続の説明](https://github.com/is-hp-is-mad/FlutifyPS#部署)を参照してください。設置後、「設定 → ネットワーク → Spotify ゲートウェイ」に HTTPS アドレスと認証情報を入力すれば使えます。

---

## 🧪 既知の注意点

- **macOS**：Developer ID 署名と公証を受けていないため、初回起動時にシステムの「プライバシーとセキュリティ」で許可する必要があります。
- **iOS**：パッケージは未署名で、iPhone にそのままではインストールできません。無料の Apple アカウントで署名したアプリは 7 日ごとに署名し直す必要があります。詳しくは [iOS の説明](docs/IOS.md)を参照してください。
- **Linux**：WebView は内蔵していません。全曲再生には、インストール済みの Google Chrome / Chromium（Widevine を含むもの）と `libmpv` が必要です。一部のデスクトップ環境では、システムトレイ / タスクバーの拡張機能が制限されます。詳しくは [Linux の説明](docs/LINUX.md)を参照してください。
- **HarmonyOS（テスト対応）**：動作しない可能性があります。アプリ内の Spotify のウェブページでログインできます（実機では未確認）。うまくいかない場合は `sp_dc` を手動で入力してください。標準の再生方式では暗号化された曲を再生できず、暗号化されていない音声（一部のポッドキャストなど）だけを再生できます。スーパー歌詞を他の画面に単独で表示することもまだできません。詳しくは [HarmonyOS の説明](docs/HARMONYOS.md)を参照してください。

問題があれば、お気軽に [Issue](https://github.com/is-hp-is-mad/Flutify/issues) を作成してください。

---

## ⚠️ 免責事項

- 本プロジェクトは非公式のサードパーティクライアントであり、**Spotify AB とは一切関係ありません**。`Spotify` は Spotify AB の登録商標です。
- 本プロジェクトは学習・研究・交流のみを目的としています。サードパーティクライアントの使用は Spotify の利用規約に違反する可能性があり、**アカウントが制限されるリスクがあるため、サブアカウントの使用をおすすめします**。使用によって生じた結果は利用者ご自身の責任となります。
- 本プロジェクトは音声や著作権のあるコンテンツを一切提供・保存しません。すべてのデータは、利用者自身の Spotify アカウントと公開されている歌詞ソースから取得されます。
- 正規版を応援し、Spotify Premium に登録してください。

---

## 📄 ライセンスと開発

- ライセンス：[MIT License](LICENSE)。同梱しているサードパーティコンポーネントの表記は [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) を参照してください。
- 開発・ビルドガイド：[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) を参照してください。

## 🙏 謝辞

フィードバックとご支援をくださった <a href="https://linux.do">LINUX DO</a> コミュニティに感謝します。
