{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.hardware.gaokun3;

  # These names come from the flake's overlay, which points at the packages
  # this repository builds with its own pinned nixpkgs rather than at copies
  # rebuilt with the consumer's. That is what keeps the kernel's derivation —
  # and so its binary cache entry — identical for every consumer.
  firmware = pkgs.linux-firmware-gaokun3;
  tools = pkgs.gaokun3-tools;

  # The initrd module set for this board. NixOS stages the root filesystem's own
  # driver, and the firmware_class path is not an initrd concern, so neither is
  # listed here.
  initrdModules = [
    "nvme"
    "phy-qcom-qmp-pcie"
    "phy-qcom-qmp-combo"
    "phy-qcom-qmp-usb"
    "phy-qcom-snps-femto-v2"
    "usb-storage"
    "uas"
    "typec"
    "pci-pwrctrl-pwrseq"
    "ath11k"
    "ath11k_pci"
    "i2c-hid-of"
    "lpasscc_sc8280xp"
    "snd-soc-sc8280xp"
    "pinctrl_sc8280xp_lpass_lpi"
  ];

  # Modules loaded early rather than left to autoload from their DT/PCI/HID
  # aliases. Each removal needs a cold-boot log, not reasoning.
  bootModules = [
    "panel-himax-hx83121a"
    "himax_hx83121a_spi"
    "msm"
    "hid_multitouch"
    "pci-pwrctrl-pwrseq"
    "ath11k_pci"
    "btqca"
    "uhid"
    "lpasscc_sc8280xp"
    "snd-soc-sc8280xp"
  ];

  # The EL2 boot chain that has to sit on the ESP.
  # systemd-boot loads the two drivers from
  # EFI/systemd/drivers, tcblaunch.exe sits at the ESP root, and the hypervisor
  # reads the three DSP images from firmware/ on the ESP. Those three come from
  # the firmware package, which keeps them uncompressed: the firmware
  # environment the kernel searches has them as .zst, which this boot chain
  # cannot read. They come from pkgs.linux-firmware-gaokun3 and not from
  # hardware.gaokun3.firmware, because only that package carries them.
  #
  # boot.loader.systemd-boot.extraFiles owns both directions: it copies these
  # files in and drops a marker under nixos/.extra-files, which the next
  # generation's install uses to delete whatever it no longer lists
  # (systemd-boot-builder.py: remove_extra_files). Turning el2.enable back off
  # therefore takes the payloads off the ESP again.
  el2EspFiles = lib.mkIf cfg.el2.enable {
    "EFI/systemd/drivers/slbounceaa64.efi" = ../../../tools/el2/slbounceaa64.efi;
    "EFI/systemd/drivers/qebspilaa64.efi" = ../../../tools/el2/qebspilaa64.efi;
    "tcblaunch.exe" = ../../../tools/el2/tcblaunch.exe;
    "firmware/qcom/sc8280xp/HUAWEI/gaokun3/qcadsp8280.mbn" = "${firmware}/lib/firmware/qcom/sc8280xp/HUAWEI/gaokun3/qcadsp8280.mbn";
    "firmware/qcom/sc8280xp/HUAWEI/gaokun3/qccdsp8280.mbn" = "${firmware}/lib/firmware/qcom/sc8280xp/HUAWEI/gaokun3/qccdsp8280.mbn";
    "firmware/qcom/sc8280xp/HUAWEI/gaokun3/qcslpi8280.mbn" = "${firmware}/lib/firmware/qcom/sc8280xp/HUAWEI/gaokun3/qcslpi8280.mbn";
  };

  # The kernel command line. root= and rootflags= are NixOS's own business, so
  # they are not listed. The plymouth entry is redundant with plymouth disabled
  # on NixOS but harmless and documents why the splash is off: plymouth draws
  # through DRM and ignores fbcon=rotate:1, so it comes out sideways on this
  # portrait panel.
  kernelParams = [
    "clk_ignore_unused"
    "pd_ignore_unused"
    "arm64.nopauth"
    "iommu.passthrough=0"
    "iommu.strict=0"
    "deferred_probe_timeout=10"
    "fw_devlink.sync_state=timeout"
    "efi=noruntime"
    "fbcon=rotate:1"
    "usbhid.quirks=0x12d1:0x10b8:0x21000000"
    "plymouth.enable=0"
  ];
in {
  options.hardware.gaokun3 = {
    enable = lib.mkEnableOption ''
      support for the Huawei MateBook E Go 2023 (gaokun3 / Qualcomm SC8280XP)
    '';

    el2.enable = lib.mkEnableOption ''
      the experimental EL2 variant, where Linux runs as a guest on the vendor
      hypervisor instead of taking the machine over. It adds a second boot menu
      entry, "NixOS (el2)", carrying pkgs.linuxPackages_gaokun3-el2, the matching
      device tree and that entry's command line, and it installs the boot chain
      the hypervisor needs onto the ESP. The normal entry keeps the stock kernel,
      so this can stay enabled and EL1/EL2 are chosen at boot; it is not a
      supported configuration
    '';

    kernelPackages = lib.mkOption {
      type = lib.types.unspecified;
      default = pkgs.linuxPackages_gaokun3;
      defaultText = lib.literalExpression "pkgs.linuxPackages_gaokun3";
      description = ''
        The gaokun3 kernel package set the normal boot entry uses. Set it to
        pkgs.linuxPackages_gaokun3-el2 to make the whole system the EL2 variant
        instead of using the el2 boot entry.
      '';
    };

    firmware = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [pkgs.linux-firmware-gaokun3];
      defaultText = lib.literalExpression "[ pkgs.linux-firmware-gaokun3 ]";
      description = ''
        Model-specific firmware packages, merged ahead of linux-firmware so the
        same name resolves to the gaokun3 copy.
      '';
    };

    binaryCache = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Use the project's Cachix cache as a substituter and trust its signing
          key, so the gaokun3 kernel is downloaded instead of compiled locally.

          Trusting a public key applies to every build on this machine, not
          only gaokun3's, which is why this is a switch. Turning it off leaves
          the system's substituter configuration untouched: the build still
          works, it just compiles the kernel here. See the README for the
          equivalent `nix.conf` and flake snippets.
        '';
      };
    };
  };

  config = lib.mkIf cfg.enable {
    boot.kernelPackages = cfg.kernelPackages;

    boot.kernelParams = kernelParams;

    # The EL2 boot chain only exists while the option is on (see el2EspFiles).
    boot.loader.systemd-boot.extraFiles = el2EspFiles;
    warnings =
      lib.optional (cfg.el2.enable && !config.boot.loader.systemd-boot.enable)
      "hardware.gaokun3.el2.enable installs its boot chain through boot.loader.systemd-boot.extraFiles; with any other boot loader those files never reach the ESP and the kernel would be started without the hypervisor it was built for"
      ++ lib.optional (cfg.el2.enable && config.boot.loader.systemd-boot.xbootldrMountPoint != null)
      "hardware.gaokun3.el2.enable writes its boot chain to bootMountPoint, which boot.loader.systemd-boot.xbootldrMountPoint replaces with the XBOOTLDR partition -- but sd-boot loads drivers only from EFI/systemd/drivers on the ESP, so with an XBOOTLDR the payloads have to be copied to the ESP by hand";

    hardware.deviceTree = {
      enable = true;
      # The kernel builds <board>-el2.dtb by applying sc8280xp-el2.dtbo to the
      # board tree (arch/arm64/boot/dts/qcom/Makefile), so the variant needs no
      # extra source here -- only this name, and only for the el2 entry below.
      name = "qcom/sc8280xp-huawei-gaokun3.dtb";
    };

    # EL2 is a boot menu alternative, not a different system: the configuration
    # above keeps the stock kernel and device tree, and this entry carries the
    # variant. slbounce's README describes exactly this shape -- "add two menu
    # items in your bootloader, specifying 'normal' and 'EL2' devicetree in each"
    # -- and it means going back to EL1 needs no configuration change, so the ESP
    # payloads (which another install sharing that ESP also uses) stay in place.
    specialisation = lib.optionalAttrs cfg.el2.enable {
      el2.configuration = {
        boot.kernelPackages = lib.mkForce pkgs.linuxPackages_gaokun3-el2;
        hardware.deviceTree.name = lib.mkForce "qcom/sc8280xp-huawei-gaokun3-el2.dtb";
        # This belongs to the EL2 entry and to nothing else. What it fixes is
        # not recorded anywhere, so it is reproduced as-is; the open divergence
        # list in CLAUDE.md says what a boot would have to show to settle it.
        boot.kernelParams = ["modprobe.blacklist=simpledrm"];
      };
    };

    # WCN6855, QCA Bluetooth and Adreno 660 firmware come from the generic
    # linux-firmware package; only the model-specific files are ours.
    hardware.enableRedistributableFirmware = lib.mkDefault true;
    # `hardware.firmware` resolves a name present in several packages to the
    # first one in its list, so our copy has to come before linux-firmware's.
    # mkBefore makes that ordering a guarantee instead of a by-product of the
    # module merge order. checks.firmware-precedence covers the result.
    hardware.firmware = lib.mkBefore cfg.firmware;

    hardware.bluetooth.enable = lib.mkDefault true;

    # The project's own cache, separate from any personal one, because its
    # beneficiaries are all gaokun3 owners and its kernel paths are long-lived
    # assets that should not be evicted with a system configuration.
    nix.settings = lib.mkIf cfg.binaryCache.enable {
      extra-substituters = ["https://gaokun3.cachix.org"];
      extra-trusted-public-keys = ["gaokun3.cachix.org-1:ikL6EofK55QEwKucrUo44SPKewscvAMJr7ibBxJtIsI="];
    };

    # nixpkgs' common config supplies the SATA, USB and HID modules NixOS'
    # default initrd list asks for; USB_PCI is re-enabled in
    # nix/config/gaokun3-extra.nix because ehci_pci/ohci_pci/xhci_pci only exist
    # with it.
    boot.initrd.availableKernelModules = initrdModules;
    boot.kernelModules = bootModules;
    # The systemd initrd's TPM2 support adds tpm-tis and tpm-crb
    # (nixos/modules/system/boot/systemd/tpm2.nix). This machine has no usable
    # TPM and the initrd needs none, so it stays off. What keeps the 90 s tpm2
    # wait away (nix/config/gaokun3-extra.nix) is TCG_TPM=m, which leaves
    # /sys/class/tpmrm absent while generators run; this line additionally keeps
    # the initrd from carrying a TPM core at all. Dropping it back to the
    # nixpkgs default only needs a cold boot to confirm systemd-tpm2-generator
    # stays out of sysinit.target.
    boot.initrd.systemd.tpm2.enable = false;
    # ath11k's probe synchronously request_module()s the QRTR family
    # (net-pf-42) from an async workqueue while qrtr.ko depends on ath11k and
    # mhi. When qrtr is not already loaded the modprobe chain can wedge the
    # module machinery in S-state for minutes, stalling the firewall service
    # and the udev event storm. Load the family before ath11k_pci.
    boot.extraModprobeConfig = ''
      softdep pinctrl_sc8280xp_lpass_lpi pre: lpasscc_sc8280xp
      softdep ath11k_pci pre: qrtr
    '';

    # udev coldplug would otherwise autoload hci_uart and probe the controller
    # while the NVM in the firmware environment is still unpatched. The loader
    # below probes it only after patch-nvm-bdaddr has written the patched copy
    # and pointed firmware_class.path at it. modprobe hci_uart by name is not
    # affected by the blacklist.
    boot.blacklistedKernelModules = ["hci_uart"];

    # The kernel's firmware search is the firmware_class.path parameter first
    # and /lib/firmware after it (drivers/base/firmware_loader/main.c: fw_path[]).
    # NixOS has no /lib/firmware -- it points the parameter at the whole
    # firmware environment instead -- so overriding the parameter for the NVM
    # below would hide every other firmware file. Restoring the fallback makes
    # that override safe, and is what the parameter is meant to sit in front of.
    systemd.tmpfiles.rules = [
      "d /lib 0755 root root -"
      "L+ /lib/firmware - - - - /run/current-system/firmware"
    ];

    # The NVM patcher rewrites qca/wcnhpnv21g.bin, which on NixOS lives in the
    # read-only store. Copy it to a writable directory, patch there, and point
    # firmware_class.path at that directory so the kernel prefers the patched
    # copy.
    #
    # Inactive between boots: it re-runs on a switch only because
    # switch-to-configuration starts the currently active targets, which pulls
    # this unit back in after the activation script rewrote firmware_class.path.
    # See CLAUDE.md's module notes before changing this.
    systemd.services.patch-nvm-bdaddr = {
      description = "Patch QCA Bluetooth NVM BDADDR";
      wantedBy = ["multi-user.target"];
      after = ["local-fs.target"];
      before = ["bluetooth.service"];
      path = [pkgs.coreutils pkgs.zstd];
      # ConditionPathExists is a [Unit] key. Systemd logs "Unknown key
      # 'ConditionPathExists' in section [Service], ignoring" when it sits in
      # serviceConfig, which is why this unit used to run on every boot and
      # fail. Which NVM file exists depends on hardware.firmwareCompression
      # (zstd for this kernel), so the source is chosen inside the script.
      unitConfig.ConditionPathExists = "/sys/module/firmware_class/parameters/path";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = pkgs.writeShellScript "patch-nvm-bdaddr" ''
          set -eu
          base=/run/current-system/firmware/qca/wcnhpnv21g.bin
          dst=/var/lib/gaokun3/firmware/qca
          mkdir -p "$dst"
          # The kernel loads .zst transparently, but the patcher needs the
          # bytes, so put an uncompressed copy in the writable directory that
          # firmware_class.path makes it prefer.
          #
          # readlink -f is load-bearing. /run/current-system/firmware is a
          # symlink farm, and with hardware.firmwareCompression the compressed
          # name is itself a link to the vendor variant
          # (wcnhpnv21g.bin.zst -> wcnhpnv21g.b9f.zst). zstd refuses to read a
          # symlink -- "Warning : ... is a symbolic link, ignoring", exit 1 --
          # so this unit failed on every boot and Bluetooth kept the NVM's
          # placeholder 00:00:00:00:5A:AD instead of the per-device address the
          # patcher derives from the DMI serial.
          if [ -f "$base" ]; then
            cp -fL "$base" "$dst/wcnhpnv21g.bin"
          elif [ -f "$base.zst" ]; then
            zstd -d -c "$(readlink -f "$base.zst")" > "$dst/wcnhpnv21g.bin"
          else
            echo "no QCA NVM firmware to patch" >&2
            exit 0
          fi
          GAOKUN_NVM_DIR="$dst" ${tools}/bin/patch-nvm-bdaddr.py
          # firmware_class.path is one directory name, not a list: the kernel
          # uses the parameter verbatim as fw_path[0] and only then falls back
          # to /lib/firmware (drivers/base/firmware_loader/main.c). A
          # colon-separated value therefore matches nothing at all, and because
          # NixOS has no /lib/firmware it takes every firmware load with it --
          # on 2026-09-27 that is exactly what happened: ath11k, the sound
          # card's topology and a660_sqe.fw all failed with -ENOENT the moment
          # this unit started succeeding, so wifi and audio died in that
          # generation. Point the parameter at the override directory alone.
          #
          # That is only safe while /lib/firmware exists, which the tmpfiles
          # rules above provide; without it nothing else would be found, so a
          # missing fallback fails the unit instead of breaking the boot.
          if [ ! -d /lib/firmware ]; then
            echo "/lib/firmware is missing; leaving the firmware search path alone" >&2
            exit 1
          fi
          echo -n /var/lib/gaokun3/firmware \
            > /sys/module/firmware_class/parameters/path
        '';
      };
    };

    # The controller reads its BDADDR from the NVM when the driver probes, so
    # the probe has to happen after the patched NVM is in place. hci_uart is
    # blacklisted from udev autoload for exactly that; this unit loads it on a
    # boot, and removes it first when it is already loaded (a switch), so the
    # fresh probe reads the NVM the patcher just wrote. Wants, not Requires:
    # if the patcher fails, Bluetooth still probes with the unpatched NVM
    # rather than not probing at all.
    systemd.services.load-hci-uart = {
      description = "Load the QCA Bluetooth driver after NVM patching";
      wantedBy = ["multi-user.target"];
      wants = ["patch-nvm-bdaddr.service"];
      after = ["patch-nvm-bdaddr.service"];
      before = ["bluetooth.service"];
      path = [pkgs.kmod];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = pkgs.writeShellScript "load-hci-uart" ''
          # A boot runs this with the module unloaded; a switch re-runs it with
          # the module bound. Unloading first makes both paths end in a fresh
          # probe, and only the switch path has anything to unload.
          if [ -d /sys/module/hci_uart ]; then
            modprobe -r hci_uart
          fi
          modprobe hci_uart
        '';
      };
    };

    # Crash records live in EFI variables (efi_pstore; patches/others/0008
    # covers the late-efivars bind, and dts/ deliberately reserves no ramoops
    # region because one cannot survive this board's reset) and appear as files
    # once the pstore filesystem is mounted; systemd-pstore then dumps them to
    # /var/lib/systemd/pstore on the boot after a crash.
    fileSystems."/sys/fs/pstore" = {
      device = "pstore";
      fsType = "pstore";
    };

    # Portrait panel: mutter reads this system-level file in every session, so
    # first-boot setup, the login screen and later accounts all come out
    # rotated. A user choosing rotation in Settings writes
    # ~/.config/monitors.xml, which takes precedence.
    environment.etc."xdg/monitors.xml".source = ./gaokun3-monitors.xml;

    # The EC temp sensor and the per-core tsens zones are known to fail and the
    # machine has sudden power-off history. Log
    # thermal and power-supply state periodically so crashes can be checked
    # against temperature and charger state afterwards.
    systemd.services.gaokun3-monitor = {
      description = "Log gaokun3 thermal and power-supply state";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = pkgs.writeShellScript "gaokun3-monitor" ''
          thermal=""
          for z in /sys/class/thermal/thermal_zone*; do
            t="$(cat "$z/type" 2>/dev/null)" || t="?"
            v="$(cat "$z/temp" 2>/dev/null)" || v="unreadable"
            thermal="$thermal $t=$v"
          done
          power=""
          for s in /sys/class/power_supply/*/; do
            [ -d "$s" ] || continue
            name="$(basename "$s")"
            type="$(cat "$s/type" 2>/dev/null)" || type="?"
            status="$(cat "$s/status" 2>/dev/null)" || status="?"
            cap="$(cat "$s/capacity" 2>/dev/null)" || cap="?"
            power="$power $name($type,$status,$cap%)"
          done
          echo "gaokun3-monitor: thermal:[$thermal] power:[$power]"
        '';
      };
    };

    systemd.timers.gaokun3-monitor = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "1min";
        OnUnitActiveSec = "5min";
        Persistent = true;
      };
    };

    # ath11k only keeps the WCN6855 alive in L2 when WoWLAN is armed. The
    # Android port does it from wpa_supplicant.conf
    # (wowlan_triggers=disconnect gtk_rekey_failure); NetworkManager's
    # wpa_supplicant backend does not apply the per-connection
    # 802-11-wireless.wake-on-wlan flag here, so arm it through cfg80211
    # before every sleep instead. iw's gtk-rekey-failure is the same trigger
    # as wpa_supplicant's gtk_rekey_failure.
    systemd.services.gaokun3-wifi-wow = {
      description = "Arm the WCN6855 WoWLAN triggers before sleep";
      wantedBy = ["sleep.target"];
      before = ["systemd-suspend.service"];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = pkgs.writeShellScript "gaokun3-wifi-wow" ''
          for phy in /sys/class/ieee80211/phy*; do
            [ -e "$phy" ] || continue
            phy=''${phy##*/}
            ${pkgs.iw}/bin/iw phy "$phy" wowlan enable disconnect gtk-rekey-failure || true
          done
        '';
      };
    };

    environment.sessionVariables.ALSA_CONFIG_UCM2 = "${pkgs.alsa-ucm-conf-gaokun3}";

    environment.systemPackages = [tools];
  };
}
