# punipuni-gha

妖怪ウォッチ ぷにぷに（`com.Level5.YWP`）4.179.0 の動的解析を、GitHub Actions の
ARM ランナー上で試すための準備リポジトリ。

> **置き場所について**: このリポジトリは、ユーザーの GitHub アカウントではなく、
> 新規に作る Muse 専用のリサーチ用 GitHub アカウント配下に **公開リポジトリ** として
> 作る前提です。本書ではアカウント名をプレースホルダで表記します:
> `muse-research-kt04/punipuni-gha`
> 実際のアカウント名が決まったら、この表記を置き換えてください。
> APK 本体は著作物でありサイズも大きい（base 74MB + arm64 split 90MB）ため、
> リポジトリには含めません（`.gitignore` 済み）。

## 背景

- ローカルの Muse VM では `/dev/kvm` がなく仮想化フラグもないため、
  x86_64 エミュレータは TCG で約32分かけてもブート完了せず、
  arm64 イメージは公式エミュレータが x86_64 ホストで起動自体を拒否した。
- そこで「ARM ホストなら arm64 エミュレータ＋KVM が成立するのでは」という仮説を、
  GitHub Actions の ARM ランナー（`ubuntu-24.04-arm`、4コア/16GB）で検証する。
- 静的解析の成果（Protocol クラス172種、認証は userId+token+aes_key、
  本体は独自 SGF／`libSGF.so` が NHN AppGuard で暗号化）は別途
  `punipuni-protocol-4.179.0.md` にまとまっている。ゲーム本体ホストの実値など
  静的で確定できなかった部分を、実通信キャプチャで確定させるのが最終目的。

## ワークフロー

### 1. `probe.yml`（最優先・成否の分かれ目）

ARM ランナーの前提条件を実測するだけのワークフロー。**まずこれだけを実行する。**

確認すること:

1. ランナーのアーキテクチャ（`uname -m` が `aarch64` か）
2. `/dev/kvm` の有無と読み書き可否
   - x86 ランナー向けの既知手順（udev ルールで `kvm` グループに 0666 を付ける）が
     ARM ランナーでも効くかを試し、適用前後で記録する
   - `kvm-ok`（cpu-checker）が使えればその結果も記録する
3. `sdkmanager` で `system-images;android-34;google_apis;arm64-v8a` が
   ARM ランナー上で取得・インストールできるか
4. AVD をヘッドレス起動し、`sys.boot_completed=1` まで到達するか（上限600秒）

判定基準（ジョブログ末尾と artifact `probe-result` の `probe-result.txt` に出る）:

| 結果 | 判定 |
|---|---|
| `KVM_ACCESS=yes` かつ `BOOT_COMPLETED=yes` | この経路は成立。`dynamic.yml` へ進める |
| `KVM_ACCESS=no` / `no-device` | ARM ランナーで KVM 不可。**この経路は終了**（Oracle 無料 ARM や実機など別経路に切り替える） |
| KVM はあるが `BOOT_COMPLETED=no` | イメージ／エミュレータ側の問題。`emulator.log` で切り分けてから再試行を判断 |

実行方法: リポジトリを `muse-research-kt04/punipuni-gha` として push 後、
GitHub の Actions タブ → **probe-arm-runner** → **Run workflow**。

### 2. `dynamic.yml`（本番・雛形）

プローブ成功後に使う。自動化範囲はここまで:

- ARM ランナー＋arm64 エミュレータ起動（`scripts/boot_emulator.sh`）
- ぷにぷに XAPK の取得（後述）→ `adb install-multiple` でインストール
- アプリ起動（メイン Activity `com.example.sgf.MainActivity`）→ タイトル到達待ち
  （30s / 90s / 210s 時点のスクリーンショット）
- mitmproxy をランナー上で起動し、エミュレータのプロキシを向ける
  （`tools/mitm_jsonl.py` で全フローを JSONL 記録）。CA 証明書は `adb root` が
  取れればシステム CA にも導入を試みる
- Frida は frida-server（android-arm64）の push／起動／`frida-ps` までの投入可否確認
- logcat、キャプチャ JSONL、スクリーンショットを artifact に残す

実行方法: Actions タブ → **dynamic-capture** → **Run workflow**。
入力で XAPK 取得元（`apkcombo` / `release`）とブート待ち上限を選べる。

### 手動フェーズ（dynamic.yml の範囲外）

新規ユーザー登録〜チュートリアル〜ステージ進行は UI 操作が要るため自動化していない。
エミュレータが使えることが確認できたら、次段階として以下のどちらかで進める:

- scrcpy 等で画面を操作しながら mitmproxy のキャプチャを取る（対話セッション）
- UI Automator / adb タップ列をシナリオ化して `dynamic.yml` にステップ追加する

詰まりどころの想定: NHN AppGuard のエミュレータ／root／Frida 検知。
検知で起動直後に終了する場合は、logcat とスクリーンショットが artifact に残るので、
そこで判断する（無理な回避工作はしない）。

## XAPK の取得について

`scripts/download_xapk.sh` がワークフロー内で取得し、SHA-256
（APKPure 掲載値と一致した実績ハッシュ）で照合してから展開する。取得方式は優先順:

1. **環境変数 `XAPK_URL`**: 直接 URL を指定
2. **`XAPK_SOURCE=release`**: GitHub Release アセットから取得（フォールバック、下記）
3. **既定（APKCombo 経由）**: 前回の静的解析で実際に取得できた手順の再現。
   ダウンロードページ
   `https://apkcombo.com/ぷにぷに/com.Level5.YWP/download/apk`
   のフォームを POST し、中間ページから CDN リンクを辿る。
   APKCombo 側の仕様変更で再現できなくなる可能性がある。

### フォールバック: Release アセットから取得する手順

APKCombo が使えない場合の確実な方法。XAPK は git には入れず、Release に置く:

1. 手元にある `punipuni_4.179.0.xapk`（SHA-256 照合済みのもの）を用意する
2. `muse-research-kt04/punipuni-gha` の Releases でタグ `apk-4.179.0` の
   Release を作り、`punipuni_4.179.0.xapk` をアセットとして添付する
   （`gh release create apk-4.179.0 punipuni_4.179.0.xapk` でも可）
3. `dynamic.yml` 実行時、入力 `xapk_source` に `release` を選ぶ
   （スクリプト側は `gh release download` を使い、同じ SHA-256 照合を通す）

## artifact の読み方

- **probe-result**（`probe.yml`）: `probe-result.txt` が判定材料。
  `KVM_ACCESS=` と `BOOT_COMPLETED=` の2行が結論。`emulator.log` は失敗時の切り分け用。
- **dynamic-capture-results**（`dynamic.yml`）:
  - `capture.jsonl`: 通信ログ（1行1フロー、method/host/path/status、ボディは
    256KB 上限で base64）。本体ホストの確定はここを見る
  - `logcat.txt`: アプリ起動〜終了のログ。AppGuard 検知やクラッシュの証拠
  - `shot_30s.png` / `shot_90s.png` / `shot_210s.png`: 画面遷移の確認
  - `frida-check.txt`: Frida 投入可否
  - `mitmdump.log`: プロキシ側のエラー（TLS ハンドシェイク失敗など）

## 制約

- GitHub Actions のジョブ上限は **6時間**。`probe.yml` は90分、
  `dynamic.yml` は180分でタイムアウト設定済み。
- ランナーは **エフェメラル**（ジョブごとに使い捨て）。AVD とシステムイメージは
  `dynamic.yml` でキャッシュするが、アプリのデータやキャプチャは artifact に
  出さない限り消える。
- 公開リポジトリ前提のため、**ユーザーのアカウント情報や個人情報を含むログを
  artifact に残さない**こと。新規ゲストアカウントでの検証に限る。
- 課金の購入確定操作は行わない。

## ファイル構成

```
.github/workflows/probe.yml    プローブ（KVM・イメージ取得・ブート可否）
.github/workflows/dynamic.yml  本番雛形（起動＋タイトル到達＋通信キャプチャ）
scripts/download_xapk.sh       XAPK 取得（APKCombo / Release / 直接URL、SHA-256照合）
scripts/boot_emulator.sh       AVD ヘッドレス起動＋boot_completed 待ち
tools/mitm_jsonl.py            mitmproxy 用 JSONL 記録 addon
```
