{pkgs, ...}: {
  # ============================================================================
  # Firmware
  # ============================================================================
  # The full linux-firmware package is ~800 MiB, too much for the small eMMC.
  # The Wyse 3040 only needs firmware for its Realtek NIC and Intel graphics.
  # Verified on the installer ISO (2026-10-19): only r8169 (RTL8168h) and
  # i915 (Cherryview) bind, no missing-firmware messages.

  hardware = {
    enableRedistributableFirmware = false;
    cpu.intel.updateMicrocode = true;
    firmware = [
      (pkgs.runCommand "wyse3040-firmware" {} ''
        mkdir -p $out/lib/firmware
        cp -rL ${pkgs.linux-firmware}/lib/firmware/{rtl_nic,i915} $out/lib/firmware/
      '')
    ];
  };

  # ============================================================================
  # Hang recovery
  # ============================================================================
  # dumont froze hard on 2026-12-15 (no log lines, no ping, ARP incomplete) and
  # stayed down until it was power-cycled by hand. The board has a hardware
  # watchdog (wdat_wdt, max 10 min) that systemd only arms at shutdown by
  # default. Feeding it at runtime reboots the box if the kernel or PID 1 stops
  # responding; kernel.panic reboots it after a panic instead of halting.

  systemd.settings.Manager.RuntimeWatchdogSec = "60s";
  boot.kernel.sysctl."kernel.panic" = 10;
}
