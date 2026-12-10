# x86_64 ランナー経路の結果（KVM＋ARM翻訳でぷにぷにを動かす試行）

実行日時: 2026-12-10 16:45〜17:45 JST
リポジトリ: https://github.com/sora-works-jp/punipuni-gha
XAPK アセット: https://github.com/sora-works-jp/punipuni-gha/releases/tag/apk-4.179.0
（SHA-256 `1b25b1644bd5e73fa487b85e0a9c6fe376d49b8b2748e5ca347f140945487bc5`、全 run で照合一致）

## 4点判定サマリ

| 項目 | 結果 |
|---|---|
| KVM 可否 | **可**。`ubuntu-24.04` 標準ランナー（AMD EPYC、svm 露出、4vCPU/15GB）で `/dev/kvm` が存在し、udev 手順後に読み書き可（`KVM_ACCESS=yes`、`emulator -accel-check`: "KVM (version 12) is installed and usable"） |
| ブート | **成功**。API 34 google_apis x86_64 が KVM 加速で `sys.boot_completed=1` 到達（API 35 も成功、API 33 もブート自体は成功） |
| インストール | **API 34/35 は成功、API 33 は失敗**（後述の翻訳層の有無による） |
| 起動 | **部分成功**。アプリは起動しスプラッシュ画面描画と実 HTTPS 接続まで進むが、**タイトル画面には到達せず**、起動後約60秒で ANR になり 600 秒観察しても回復しない（API 34/35 とも同症状） |

## 環境としての結論

**GitHub Actions x86_64 ランナー＋KVM エミュレータという「環境」自体は構築できた。**
残る壁は環境ではなく、arm64 専用ネイティブ（libSGF.so＋NHN AppGuard）を
ARM→x86 翻訳層（libndk_translation）で実行する際のアプリ側フリーズである。
回避工作（AppGuard 無効化等）は行わない方針のため、この経路でのタイトル到達はここまでとする。
動的解析の本命は引き続き arm64 ネイティブ環境（Oracle Cloud ARM / 実機）。

## run 一覧

| # | Run | 内容 | 結果 |
|---|---|---|---|
| 1 | [48498436566](https://github.com/sora-works-jp/punipuni-gha/actions/runs/48498436566) | probe-x86 初回 | `KVM_ACCESS=yes` を確認。ただし `setup-android@v3` が廃止済み legacy パッケージ `tools` の取得に失敗し後段未達（→ packages を `platform-tools` に固定して解消） |
| 2 | [48498621789](https://github.com/sora-works-jp/punipuni-gha/actions/runs/48498621789) | probe-x86 2回目 | avdmanager が AVD を `$HOME/.config/.android/avd` に作り emulator が見つけられず "Unknown AVD name [puni_x86]" で即死、`adb wait-for-device` が固まったため手動キャンセル（→ `ANDROID_AVD_HOME=$HOME/.android/avd` に固定＋adb 待ちに timeout を付けて解消） |
| 3 | [48501369802](https://github.com/sora-works-jp/punipuni-gha/actions/runs/48501369802) | probe-x86 本番確認（API 34） | 4マーカー全て yes。30秒時点でスプラッシュ描画、約90秒で ANR ダイアログ表示 |
| 4 | [48502481741](https://github.com/sora-works-jp/punipuni-gha/actions/runs/48502481741) | dynamic-x86 長時間観察（API 34、600秒） | スプラッシュから最後まで進まず。ANR 11回、Wait を押しても約60秒周期で再発 |
| 5 | [48504737905](https://github.com/sora-works-jp/punipuni-gha/actions/runs/48504737905) | dynamic-x86（API 33） | 翻訳層が無くインストール不可（下記） |
| 6 | [48505247804](https://github.com/sora-works-jp/punipuni-gha/actions/runs/48505247804) | dynamic-x86（API 35、600秒） | API 34 と同症状。ANR 8回、スプラッシュのまま終了 |

## 証拠（抜粋）

### 翻訳層の有無（API レベルで異なる）

- API 34 / 35 google_apis x86_64:
  `ro.product.cpu.abilist = x86_64,arm64-v8a`、`ro.dalvik.vm.native.bridge = libndk_translation.so`
  → arm64 split を含む install-multiple が成功（`primaryCpuAbi` は翻訳経由）。
- API 33 google_apis x86_64:
  `abilist = x86_64` のみ、`native.bridge = 0`
  → `Failure [INSTALL_FAILED_NO_MATCHING_ABIS: Failed to extract native libraries, res=-113]` でインストール不可。

### 起動後の挙動（API 34、run 3/4）

- 起動 Activity はマニフェスト確認済みの `com.Level5.YWP/com.example.sgf.MainActivity`。
  topResumedActivity は観察中ずっとこの Activity で、プロセスは 600 秒間生存し続けた。
- 30秒時点のスクリーンショットでスプラッシュ（コラボキービジュアル）描画を確認。
  ネイティブ描画自体は翻訳経由で動作している。
- アプリの実通信を確認: `com.Level5.YWP` プロセスが `211.110.8.206:443` へ HTTPS 接続
  （ss スナップショットに CLOSE-WAIT で残存。サーバー側応答 25 バイトを受信済みだが
  アプリ側が読みにいけていない状態）。
- 初回起動プロセス（run 3）は起動約5秒で死亡:
  `Fatal signal 4 (SIGILL), code -6 (SI_TKILL from pid 1911223836, uid 30928)`。
  送信元 pid/uid が文字化けした値は翻訳層が合成した crash 情報とみられる。
  monkey で再起動した2代目は生存し、上記のスプラッシュ＋通信まで進んだ。

### フリーズの様相（API 34 run 4 / API 35 run 6）

- ANR の Subject:
  - API 34: `Timed out while trying to bind`（約60秒周期で再発、計11件の ANR trace）
  - API 35: `executing service com.Level5.YWP/com.google.android.datatransport.runtime.scheduling.jobscheduling.JobInfoSchedulerService, waited 151226ms`（計8件）
  → 詰まる対象は毎回変わる（＝特定サービスの不具合ではなく、プロセス全体が止まる症状）。
- ANR trace の Waiting Channels でアプリの**全スレッドが `do_signal_stop`**（停止状態）。
  ps でもプロセス状態が `T`。
- `debuggerd <pid>` でも tombstoned 応答タイムアウト
  （`libdebuggerd_client: failed to read status response from tombstoned: timeout reached?`）で、
  アプリ側スタックを取得できない。通常の「重くて遅い」状態ではこうはならない。
- API 35 では生存したプロセスのメインスレッドにも SIGILL の fatal signal ログが出たが
  プロセスは死ななかった（ハンドラで処理されたとみられる）。翻訳層と AppGuard の
  シグナル／ptrace まわりの相互作用でプロセスが停止状態に陥る、という絵が最も整合する。
- リソース不足ではない: エミュレータ 4GB/4コア、観察 600 秒、Wait 継続投入でも無変化。
  スクリーンショットは全区間スプラッシュ同一（変化はステータスバーの時計のみ）。

## 副次的な成果

- XAPK の Release 配信経路が確立（`scripts/download_xapk.sh` の `XAPK_SOURCE=release`、
  SHA-256 照合つき）。今後どの環境でも同じバイナリを確実に取得できる。
- x86 ランナーで KVM エミュレータを回すための落とし穴2件を特定しワークフローに反映済み:
  (1) setup-android v3 の `tools` パッケージ問題、(2) ANDROID_AVD_HOME の不一致問題。
  `probe-x86.yml` / `dynamic-x86.yml` はそのまま再実行可能な形で残してある
  （dynamic-x86 は `api_level` 入力で 33/34/35 切替可）。
- 証拠ファイル一式（logcat、ANR trace、スクリーンショット）は各 run の artifact
  （保持14日）のほか、手元では `~/workspace/punipuni-work/gha-evidence/` に
  run 4 / run 6 分を保存済み。

## 次の選択肢（未実施）

- Oracle Cloud Always Free の ARM VM（Ampere A1）で arm64 エミュレータ／ReDroid を回す
  （申し込み時のカード認証のみユーザー作業）。
- ユーザーの Android 実機（arm64 ネイティブ）＋ PCAPdroid 等でキャプチャ。
- いずれも arm64 ネイティブ実行なので、今回の翻訳層フリーズは原理的に回避できる。

## 追記（2026-12-10 19:15）: 試行A（ReDroid）・試行B（QEMU＋BlissOS）も実施済み

ユーザーの「環境が整うまで決して終わるな、最悪 Android VM 自作も可」の指示で
追加試行した。詳細は [REDROID_BLOSS_RESULT.md](REDROID_BLOSS_RESULT.md)。
要点: 両環境とも GHA x86_64 上で構築・ブート・インストールまでは成功したが、
タイトル到達はならなかった。ReDroid（libndk）はプロセス初期化で SIGSEGV、
BlissOS（libhoudini）は SIGSYS（seccomp）→ SIGSEGV のクラッシュループ。
3環境とも落ち方は違うが、共通項は「x86 上の ARM 翻訳層 × AppGuard を含む
ネイティブ初期化」で、素の環境では翻訳経由の実行は成立しないという結論。
残る経路は上記の arm64 ネイティブ2択（Oracle Cloud ARM／実機）のみ。
