{
  # SO-101（Feetech STS3215 USB-Serial 変換基板）の固定デバイス名とアクセス権限。
  # 複数台運用を想定して 0 始まりの番号付き（so101_leader0 / so101_follower0）を主とし、
  # 1 台目には既定の互換 symlink（so101_leader / so101_follower）も併設する。
  # udev の処理順（ID_SERIAL_SHORT 生成順）に依存しないよう sysfs の ATTRS{serial} で照合する。
  services.udev.extraRules = ''
    # Unit 0
    SUBSYSTEM=="tty", ATTRS{idVendor}=="1a86", ATTRS{idProduct}=="55d3", ATTRS{serial}=="5B7B015151", SYMLINK+="so101_leader0 so101_leader", GROUP="dialout", MODE="0660", TAG+="uaccess"
    SUBSYSTEM=="tty", ATTRS{idVendor}=="1a86", ATTRS{idProduct}=="55d3", ATTRS{serial}=="5B7B016058", SYMLINK+="so101_follower0 so101_follower", GROUP="dialout", MODE="0660", TAG+="uaccess"

    # Camera 0 (Logitech HD Webcam C615)
    SUBSYSTEM=="video4linux", ATTR{index}=="0", ATTRS{idVendor}=="046d", ATTRS{idProduct}=="082c", ATTRS{serial}=="8B9632A0", SYMLINK+="so101_cam0", GROUP="video", MODE="0660", TAG+="uaccess"
  '';

  # 任意の V4L2 USB カメラ利用向け。dialout は base.nix で付与済み。
  users.users.user.extraGroups = [ "video" ];
}
