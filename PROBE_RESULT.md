# プローブ結果（GitHub Actions ARMランナー）

実行日時: 2026-12-10 01:28〜01:30 JST
リポジトリ: https://github.com/sora-works-jp/punipuni-gha
Run 1: https://github.com/sora-works-jp/punipuni-gha/actions/runs/48349434586
Run 2（modprobe追加）: https://github.com/sora-works-jp/punipuni-gha/actions/runs/48349692925

## 判定: 経路終了（KVM不可）

- ランナー実体: `ubuntu-24.04-arm`、aarch64、4コア、メモリ15Gi、ディスク145G。ハイパーバイザは Microsoft（Azure）。
- `/dev/kvm` は **デバイス自体が存在しない**（KVM_ACCESS=no-device、2回とも同一）。
- udev ルール（x86ランナーで知られる手順）を適用しても出現せず。`udevadm trigger` は "Failed to open the device 'kvm': Invalid argument"。
- `sudo modprobe kvm` 後も /dev/kvm は出現せず、lsmod にも載らない。/sys/module/kvm はあるが、デバイスノードが作られない＝ネスト仮想化（EL2）がゲストに露出していない。
- kvm-ok の結果も "INFO: /dev/kvm does not exist"。
- なお両runとも後段の "Set up Android SDK"（setup-android@v3）ステップでジョブ自体は失敗終了したが、KVM不在が先に確定しているため判定には影響しない。

## 結論

GitHub Actions の ARM ランナーでは arm64 Android エミュレータのハードウェア加速が使えず、この経路では動的解析は成立しない。TCGのみのブートはローカルVMで実測済みの通り実用速度が出ないため、追試しない。

次善策: Oracle Cloud Always Free の ARM VM（Ampere A1、KVM/ReDroid）、またはユーザーの Android 実機。
