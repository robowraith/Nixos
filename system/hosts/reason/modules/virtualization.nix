{
  lib,
  username,
  ...
}: {
  # Runs ResMon Plus (Contec RS10 sleep-apnea software) in a Windows VM —
  # the app doesn't work under Wine, but runs fine on stock Windows 11.
  #
  # onBoot = "ignore" keeps the daemon idle until a VM is started by hand.
  virtualisation.libvirtd = {
    enable = true;
    onBoot = "ignore";
    # Windows 11 setup requires an emulated TPM 2.0 + secure-boot-capable
    # UEFI firmware; without it setup's hardware check blocks the install.
    qemu.swtpm.enable = true;
  };
  programs.virt-manager.enable = true;

  # nixpkgs' libvirtd module puts cloud-hypervisor on virtchd's PATH
  # unconditionally, and cloud-hypervisor-53.1 is marked insecure
  # (GHSA-v7p5-939x-236r), which fails evaluation. We only run QEMU VMs,
  # so the Cloud Hypervisor driver gets no binary. Drop this once nixpkgs
  # ships a fixed cloud-hypervisor.
  systemd.services.virtchd.path = lib.mkForce [];

  users.users.${username}.extraGroups = ["libvirtd"];
}
