{
  lib,
  pkgs,
  username,
  ...
}: {
  virtualisation.libvirtd = {
    enable = true;
    onBoot = "ignore";
  };
  programs.virt-manager.enable = true;

  # nixpkgs' libvirtd module puts cloud-hypervisor on virtchd's PATH
  # unconditionally, and cloud-hypervisor-53.1 is marked insecure
  # (GHSA-v7p5-939x-236r), which fails evaluation. We only run QEMU VMs,
  # so the Cloud Hypervisor driver gets no binary. Drop this once nixpkgs
  # ships a fixed cloud-hypervisor.
  systemd.services.virtchd.path = lib.mkForce [];

  users.users.${username}.extraGroups = ["libvirtd"];

  environment.systemPackages = with pkgs; [
    vagrant
  ];
}
