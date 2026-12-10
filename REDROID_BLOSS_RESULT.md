# 試行A（ReDroid）／試行B（QEMU＋BlissOS）の結果

実行日時: 2026-12-10 17:46〜 JST
リポジトリ: https://github.com/sora-works-jp/punipuni-gha
XAPK アセット: https://github.com/sora-works-jp/punipuni-gha/releases/tag/apk-4.179.0
（SHA-256 `1b25b1644bd5e73fa487b85e0a9c6fe376d49b8b2748e5ca347f140945487bc5`、全 run で照合一致）

前提（前回 X86_PROBE_RESULT.md）: GHA x86_64＋KVM エミュレータではブート／
インストール／起動／実 HTTPS 接続まで成功したが、起動約60秒でアプリ全スレッドが
do_signal_stop で凍結しタイトル未到達。翻訳層（libndk_translation）×AppGuard の
シグナル/ptrace 相互作用が最有力。今回の2試行は「実行基盤」と「翻訳層実装」を
それぞれ変えて切り分けるもの。

## 試行A: ReDroid on GHA x86_64 — 環境構築は成功、アプリは初期化段階で SIGSEGV

| Run | 内容 | 結果 |
|---|---|---|
| [48508250435](https://github.com/sora-works-jp/punipuni-gha/actions/runs/48508250435) | 初回 | binder はロード可。redroid.py が依存不足（ModuleNotFoundError: tqdm）で停止 |
| [48508470609](https://github.com/sora-works-jp/punipuni-gha/actions/runs/48508470609) | Android 12.0.0_64only＋libndk | 下記 |
| [48509679334](https://github.com/sora-works-jp/punipuni-gha/actions/runs/48509679334) | Android 11.0.0＋libndk（script 公式の動作確認済み構成） | 下記 |

### 環境面の確定事項（重要）

- **binder_linux は GHA x86_64 ランナーでロード可能**（kernel 7.0.0-1020-azure /
  7.0.0-1018-aws の両方で確認）。`modprobe binder_linux devices="binder,hwbinder,vndbinder"` 成功。
  ただし /dev 直下にノードが自動生成されないため、binderfs をマウントして
  /dev/binder 等を symlink で用意する必要があった（ワークフローに反映済み）。
  ashmem_linux はモジュール自体が無く、`androidboot.use_memfd=1` で代替した。
- **ReDroid 自体は正常動作**: redroid-script で `redroid/redroid:12.0.0_64only_ndk`
  （および 11.0.0 版）を自作し、コンテナは約20秒で sys.boot_completed=1 到達。
  abilist に arm64-v8a、native.bridge=libndk_translation.so を確認。
- **インストール成功**: install-multiple で Success、primaryCpuAbi=arm64-v8a（両 Android 版とも）。

### アプリの落ちた地点

- **Android 12 (64only)**: 起動直後（プロセス開始から約60ms）、
  アプリプロセスのスレッドが libndk_translation.so の
  `ndk_translation::AppProcessPostInit()+50` で **SIGSEGV**（fault addr 0x0）。
  プロセスはゾンビ化し、約95秒後に ActivityManager が死亡を記録。
  スプラッシュすら描画されず、60秒時点の画面は ReDroid のランチャー。
- **Android 11**: 初代プロセスが起動約1秒で **SIGSEGV**（SEGV_MAPERR、翻訳済み
  コード領域とみられるアドレス）。その後 ANR in com.Level5.YWP を記録。
  残留プロセス（pid 2166/2190）は300秒間 pidof に応答し続けたが、前面 Activity は
  終始ランチャーで、スクリーンショットの変化はステータスバーの時計のみ。
  アプリのソケットは観察中ずっと観測されなかった（最終 ss の CLOSE-WAIT 群は
  他コンポーネントのものでアプリ帰属は確認できず）。
- 判定: **タイトル未到達**。エミュレータ経路より手前（プロセス初期化段階）で
  翻訳層が落ちる。ReDroid という基盤自体は立ったが、libndk_translation と
  本アプリ（AppGuard の初期化を含む）の相性はエミュレータ以上に悪い、という結果。
- 証拠: ~/workspace/punipuni-work/gha-evidence/runA1-redroid12/ と runA2-redroid11/
  （result.txt、logcat.txt、スクリーンショット）。各 run の artifact（保持14日）にも同一物。

## 試行B: QEMU + BlissOS 15（libhoudini）— 自作VMは起動したが、アプリは Houdini 下でクラッシュループ

| Run | 内容 | 結果 |
|---|---|---|
| [48510901780](https://github.com/sora-works-jp/punipuni-gha/actions/runs/48510901780) | 初回 | sha256 の URL 構築ミス（`...iso/download.sha256` にして 404 HTML を取得）で照合前に停止。ISO 本体の computed sha256 は公式値と一致していた |
| [48511381473](https://github.com/sora-works-jp/punipuni-gha/actions/runs/48511381473) | sha256 修正後 | ISO 照合 OK・抽出 OK。QEMU が /dev/kvm の権限不足（`crw-rw---- root kvm`）で起動できず |
| [48512013266](https://github.com/sora-works-jp/punipuni-gha/actions/runs/48512013266) | udev 修正後 | ワークフローのバグでハング（boot_attempt の `$(...)` 捕捉 pipe を QEMU が握り続け関数が返らない）。38分で手動 cancel |
| [48518759793](https://github.com/sora-works-jp/punipuni-gha/actions/runs/48518759793) | QEMU stdout リダイレクト修正後 | カーネルは起動するが initrd の "Detecting Android-x86..." で停止。自作 cmdline の `SRC=/dev/vda` が init の検出ロジックに合わなかった |
| [48521445014](https://github.com/sora-works-jp/punipuni-gha/actions/runs/48521445014) | SRC を空にし ISO を CD-ROM として検出させる方式 | **ブート成功**。下記 |

### 環境面の確定事項

- イメージ: BlissOS 15.9.2（Android 12）gapps 公式 ISO
  `Bliss-v15.9.2-x86_64-OFFICIAL-gapps-20241012.iso`（2.0GB）
  入手元: https://sourceforge.net/projects/blissos-x86/files/Official/BlissOS15/Gapps/Generic/
  SHA-256: `0d95b2d15a2c5e24b5fb21d068780ee6061213b45dd7dd8550f6bafc096ec713`（公式 .sha256 と一致）
- **QEMU 自作 VM で BlissOS が完全ブートした**（sys.boot_completed=1）。
  決め手は cmdline を自作しないこと: SRC を空にすると initrd の init が
  CD-ROM 上の ISO から system.sfs を自動検出する（init スクリプト 317/322 行目の
  ロジック）。DATA は別途用意した ext4 ディスク（/dev/vdb）を割り当てた。
  adb は Bliss の BASS パラメータ `FORCE_USE_ADB_CLIENT_MODE=2` で TCP 5555 に有効化。
- abilist = x86_64,arm64-v8a,x86,armeabi-v7a,armeabi、native.bridge = **libhoudini.so**。
  **インストール成功**（install-multiple Success、primaryCpuAbi=arm64-v8a）。

### アプリの落ちた地点

- MainActivity 起動のたびに同じパターンで落ちる（logcat に Fatal signal が6件以上）:
  1. houdini 初期化は成功（`Initialize library(version: 12.0.0a_z.38818.m) successfully`）
  2. ヘルパープロセス `main` が **Fatal signal 31 (SIGSYS), code 1 (SYS_SECCOMP)**
     — seccomp フィルタに抵触する syscall で kill される
  3. 直後にアプリ本体が libhoudini.so 内で **SIGSEGV**（fault addr 0x1、
     バックトレースは libhoudini.so の同一アドレス群で毎回一致）
  4. システムが再起動を繰り返しクラッシュループになる
- 観察期間中、前面は BlissOS のロック画面のままでアプリ画面は一度も出なかった。
  t=30/60s に pidof が応答したのは Firebase 系サービスのバックグラウンドプロセスで、
  そちらも t=90s までに死亡。アプリのソケットは観測されなかった
  （最終 ss の Google 系接続はシステムコンポーネントのもの）。
- 判定: **タイトル未到達**。ndk（試行A／エミュレータ）とは異なる翻訳層 Houdini でも、
  アプリ側のネイティブ初期化（AppGuard の loader とみられる `main` プロセス）が
  seccomp に阻まれ、翻訳層ごと落ちる。翻訳層の実装差では回避できなかった。
- 証拠: ~/workspace/punipuni-work/gha-evidence/runB-bliss/
  （bliss-result.txt、serial.log、logcat.txt 10.9MB、スクリーンショット）。
  各 run の artifact（保持14日）にも同一物。

## 総合結論

- **「環境」としては両方とも構築できた**: ReDroid（binder＋Docker）も、
  QEMU＋BlissOS 自作 VM も、GHA x86_64 上でブート→インストールまで再現性のある
  ワークフローとして残っている（`redroid.yml` / `qemu-bliss.yml`）。
- しかし成功定義「タイトル画面到達＋プロセス3分以上生存」は **A・B とも未達**。
  落ち方は3環境で三者三様（エミュレータ=凍結、ReDroid=初期化 SIGSEGV、
  BlissOS=SIGSYS→SIGSEGV のループ）だが、共通項は一貫して
  **x86 上の ARM 翻訳層 × AppGuard を含むネイティブ初期化**であり、
  素の環境の範囲では翻訳経由の実行は成立しないという結論に収束した。
  AppGuard の回避工作は方針として行わないため、x86 経路はここまでとする。

## 残る経路（両方ダメだった場合）

- Oracle Cloud Always Free の ARM VM（Ampere A1、2 OCPU/12GB）で arm64 ネイティブ
  実行（エミュレータ or ReDroid arm64）。申し込み時のカード認証のみユーザー作業。
  注意: 7日間低利用でのインスタンス回収ポリシー、人気リージョンの容量不足。
- ユーザーの Android 実機（arm64 ネイティブ）＋ PCAPdroid 等でキャプチャ。
- いずれも arm64 ネイティブ実行なので、翻訳層起因の問題は原理的に回避できる。
