# NixOS configuration for the Lenovo Legion laptop (hostname: legion).
#
# Hardware: AMD Ryzen 5 4600H (Renoir) + NVIDIA RTX 2060 Mobile (TU106M),
# Lenovo Hybrid Mode OFF (dGPU-only, no AMD iGPU in lspci), Intel AX200 Wi-Fi.
# See README.md for the full decision log and INSTALL.txt for install steps.
#
# SECURITY INVARIANT: no passwords, password hashes, tokens or private keys
# in this repo. The user password is set interactively during installation
# (nixos-enter ... passwd ampekk) and with it mutableUsers stays enabled.

{ config, lib, pkgs, ... }:

{
  imports = [
    ./hardware-configuration.nix # generated on target; stub until then
  ];

  # ---------------------------------------------------------------------------
  # Boot / kernel
  # ---------------------------------------------------------------------------
  boot.loader.systemd-boot = {
    enable = true;
    configurationLimit = 10; # prune old entries so the ESP cannot fill up
  };
  boot.loader.efi.canTouchEfiVariables = true;
  # NOTE: systemd-boot expects the ESP mounted at /boot (= efiSysMountPoint).
  # Partitioning itself is manual/flexible; see INSTALL.txt.

  boot.kernel.sysctl = {
    # Required by many Proton/umu games (Steam, umu-launcher).
    "vm.max_map_count" = 2147483642;
  };
  # Ryzen temperature sensor for lm-sensors / btop.
  boot.kernelModules = [ "k10temp" ];
  # ---------------------------------------------------------------------------
  # Custom Mounts
  # ---------------------------------------------------------------------------
  fileSystems."/home/ampekk/Drive" = {
  device = "/dev/disk/by-uuid/e9a7b435-cbd7-5edf-604e-ed9781bcb475";
  fsType = "btrfs";            # or "ext4", "vfat", etc. — must match TYPE above
  options = [ "nofail" ];      # nofail: boot continues if this disk is absent
  };
  # ---------------------------------------------------------------------------
  # Networking / locale / time
  # ---------------------------------------------------------------------------
  networking.hostName = "legion";
  networking.networkmanager.enable = true;

  time.timeZone = "Europe/Warsaw";

  i18n.defaultLocale = "pl_PL.UTF-8";
  i18n.supportedLocales = [
    "pl_PL.UTF-8/UTF-8"
    "en_US.UTF-8/UTF-8"
  ];
  console.keyMap = "pl";
  services.xserver.xkb.layout = "pl";

  # ---------------------------------------------------------------------------
  # Firmware / hardware
  # ---------------------------------------------------------------------------
  # AX200 Wi-Fi firmware etc. (AMD microcode comes from hardware-configuration.nix)
  hardware.enableRedistributableFirmware = true;

  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
  };
  # KDE Plasma has its own Bluetooth applet; deliberately no blueman.

  # --- NVIDIA: dGPU-only laptop (Hybrid Mode OFF, no iGPU present) ---
  # Hence deliberately NO hardware.nvidia.prime.* offload config: there is no
  # AMD GPU bus to reference. If Hybrid Mode is ever turned ON in firmware,
  # PRIME offload must be added (bus IDs from `lspci`) or graphics will break.
  services.xserver.videoDrivers = [ "nvidia" ];
  hardware.nvidia = {
    modesetting.enable = true;
    # RTX 20xx (Turing+) supports the open kernel modules.
    open = true;
    # Runtime power management is mainly for hybrid/offload setups; with the
    # dGPU as the only display device we leave it off for suspend reliability.
    powerManagement.enable = false;
    nvidiaSettings = true;
    package = config.boot.kernelPackages.nvidiaPackages.production;
  };

  # VAAPI video acceleration through the NVIDIA driver (tested post-install;
  # per-app flags may still be needed, see README.md troubleshooting).
  hardware.graphics = {
    enable = true;
    extraPackages = [
      pkgs.nvidia-vaapi-driver
    ];
  };

  # Controllers for Steam (Steam's module also defaults this on).
  hardware.steam-hardware.enable = true;

  # ---------------------------------------------------------------------------
  # Audio (PipeWire replaces PulseAudio/ALSA daemons)
  # ---------------------------------------------------------------------------
  security.rtkit.enable = true; # realtime scheduling for PipeWire
  services.pipewire = {
    enable = true;
    alsa = {
      enable = true;
      support32Bit = true; # 32-bit audio (Wine/Steam paths)
    };
    pulse.enable = true;
  };

  # ---------------------------------------------------------------------------
  # Desktop: KDE Plasma 6 + SDDM
  # ---------------------------------------------------------------------------
  services.displayManager.sddm.enable = true;
  services.desktopManager.plasma6.enable = true;

  # File portals for Flatpak / screen sharing under KDE.
  xdg.portal.extraPortals = [
    pkgs.kdePackages.xdg-desktop-portal-kde
  ];

  # ---------------------------------------------------------------------------
  # Services
  # ---------------------------------------------------------------------------
  services.printing = {
    enable = true;
    # No vendor drivers baked in yet (printer model unknown; many network
    # printers work driverless via IPP Everywhere). Add e.g. gutenprint/hplip
    # here once the printer is known.
  };
  # mDNS: printer discovery + .local hostnames.
  services.avahi = {
    enable = true;
    openFirewall = true;
  };

  services.udisks2.enable = true; # backend for gnome-disk-utility / automount
  services.gvfs.enable = true; # Dolphin trash, MTP, SMB, file dialogs
  services.fwupd.enable = true; # LVFS firmware updates (AX200, NVMe, ...)

  # KDE power profiles (PowerDevil). Do NOT combine with TLP.
  services.power-profiles-daemon.enable = true;

  # Scrub only when the generated root filesystem actually is Btrfs
  # (partitioning/filesystem choice stays flexible; ext4 roots skip this —
  # enabling it unconditionally fails an assertion on non-Btrfs roots).
  services.btrfs.autoScrub = lib.mkIf (config.fileSystems."/".fsType == "btrfs") {
    enable = true;
  };

  services.flatpak.enable = true;

  # NOTE: `services.flatpak.remotes` does not exist in NixOS 26.11 (verified
  # against the pinned nixpkgs), so Flathub is registered with the standard
  # systemd-service pattern instead. Revisit if/when the option appears.
  systemd.services.flatpak-repo = {
    description = "Add the Flathub Flatpak repository";
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    path = [
      pkgs.flatpak
      pkgs.coreutils # sleep / seq for the retry loop below
    ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      # Retry loop is load-bearing: network-online.target / nm-online -s
      # can fire before DHCP/DNS are actually usable. Observed at first
      # boot (2026-12-24): unit ran at 11:19:51, failed with "Could not
      # resolve hostname" at 11:19:52, and eno1 only got its IPv4 address
      # at 11:19:54. With a single attempt and no Restart= the unit stayed
      # failed forever and Flathub was never added. --system is explicit
      # (this unit runs as root, so it adds the system-wide remote in
      # /var/lib/flatpak that every user sees).
      for attempt in $(seq 1 30); do
        if flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo; then
          exit 0
        fi
        echo "flatpak-repo: attempt $attempt/30 failed, retrying in 5s" >&2
        sleep 5
      done
      echo "flatpak-repo: giving up after 30 attempts; add it manually with: sudo flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo" >&2
      exit 1
    '';
  };

  # NOTE: `virtualisation.libvirtd.qemu.ovmf` was removed in 26.11 — all
  # OVMF firmware images are included with QEMU by default now.
  virtualisation.libvirtd.enable = true;

  # ---------------------------------------------------------------------------
  # Programs with dedicated modules
  # ---------------------------------------------------------------------------
  programs.steam = {
    enable = true;
    remotePlay.openFirewall = true; # Steam Remote Play / streaming
    dedicatedServer.openFirewall = true;
  };
  programs.gamemode.enable = true;

  # Seamless AppImage execution (Gear Lever is the manager app, see packages).
  programs.appimage = {
    enable = true;
    binfmt = true;
  };

  # Run unpackaged dynamic binaries (downloads, some AppImages/tooling).
  programs.nix-ld.enable = true;

  # `nh os switch` without arguments targets the live config below.
  programs.nh = {
    enable = true;
    flake = "/etc/nixos";
  };

  # NOTE: there is no `programs.hunspell` module in 26.11 (verified by
  # evaluation). Dictionaries are plain packages; apps (LibreOffice, KDE
  # Sonnet) find them under share/hunspell in the system profile.
  # pkgs.hunspellDicts.pl_PL is in environment.systemPackages below.

  # ---------------------------------------------------------------------------
  # User (password intentionally unset in git — set during install)
  # ---------------------------------------------------------------------------
  users.users.ampekk = {
    isNormalUser = true;
    description = "ampekk";
    extraGroups = [
      "wheel"
      "networkmanager"
      "video"
      "audio"
      "libvirtd"
      "kvm"
    ];
    # mutableUsers stays at its default (true) so the interactively-set
    # password from installation persists across rebuilds.
  };

  # ---------------------------------------------------------------------------
  # Packages
  # ---------------------------------------------------------------------------
  environment.systemPackages = with pkgs; [
    # Base tooling (git/gh needed for the clone -> rebuild -> commit-back loop)
    git
    gh
    nano
    icu.dev
    icu
    android-tools
    peazip

    # OrcaSlicer
    orca-slicer

    #VSCode
    vscode

    # OpenCode: desktop client (Electron) + CLI sharing one config
    opencode-desktop
    opencode
    wget
    pciutils # lspci (hardware diagnostics from future agents)
    usbutils # lsusb

    # System monitors / info (`sensors` CLI reads k10temp/NVMe hwmon;
    # the kernel module alone does not provide the command)
    lm_sensors
    btop
    fastfetch

    # Polish spellcheck dictionary (share/hunspell in profile)
    hunspellDicts.pl_PL

    # Browsers / stores
    google-chrome # unfree; see nixpkgs.config.allowUnfree below

    # Gaming
    umu-launcher # `umu-run` — Proton launches outside Steam
    mangohud # overlay (configure in ~/.config/MangoHud)
    heroic

    # Disk / image management
    gnome-disk-utility # GNOME Disks
    gearlever # AppImage manager (nixpkgs attr is `gearlever`, no hyphen)

    # KDE applications (some already ship with Plasma; listing the full
    # requested set explicitly to make intent durable for future editors)
    kdePackages.dolphin
    kdePackages.konsole
    kdePackages.kate
    kdePackages.gwenview
    kdePackages.okular
    kdePackages.spectacle # NOTE: singular `spectacle` in 26.11 (verified by evaluation)
    kdePackages.ark
    kdePackages.partitionmanager
    kdePackages.filelight
    kdePackages.kdeconnect-kde
    kdePackages.kcalc

    # Material You colors from the current wallpaper (Plasma widget +
    # CLI in one package; add the widget to the desktop after install and
    # enable its autostart option so themes follow wallpaper changes)
    kde-material-you-colors
  ];

  environment.sessionVariables = {
    # NOTE (deferred): NIXOS_OZONE_WAYLAND=1 would make wrapped Electron/
    # Chromium apps (opencode-desktop, Chrome) run native-Wayland instead of
    # XWayland. App-specific downsides exist (screen-share picker, decorations,
    # VAAPI changes) — test per-app after install before setting it globally.
    # See README.md "Deferred / known-open items".
    EDITOR = "nano";
    # VS Code Copilot agent host: its bundled runtime dlopen()s bare-soname
    # libssl.so.3/libcrypto.so.3 ("Copilot needs OpenSSL 3 ... then restart
    # the agent host"). Neither fix that works on FHS distros helps here:
    # programs.nix-ld.libraries already contains OpenSSL, but the runtime's
    # interpreter is patched to the Nix glibc loader (which ignores
    # NIX_LD_LIBRARY_PATH), and /run/current-system/sw/lib is not in that
    # loader's search path. LD_LIBRARY_PATH is the search path it does use;
    # the VS Code wrapper prefixes its own entry and preserves this one.
    LD_LIBRARY_PATH = lib.makeLibraryPath [ pkgs.openssl ];
    # NVIDIA VAAPI (see hardware.graphics above)
    LIBVA_DRIVER_NAME = "nvidia";
    NVD_BACKEND = "direct";
  };

  fonts.packages = with pkgs; [
    noto-fonts
    nerd-fonts.jetbrains-mono
  ];

  # ---------------------------------------------------------------------------
  # Nix itself
  # ---------------------------------------------------------------------------
  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    # auto-optimise-store deliberately omitted: hardlink optimisation and
    # Btrfs interact poorly (fragmentation/perf); revisit only if on ext4.
  };

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };

  nixpkgs.config.allowUnfree = true; # Steam, Chrome, NVIDIA driver

  # ---------------------------------------------------------------------------
  # Version marker — set once at install time, NEVER change afterwards.
  # (Changing it does not upgrade/delete anything; it only asserts that
  #  stateful defaults were chosen for this release.)
  # ---------------------------------------------------------------------------
  system.stateVersion = "26.11";
}
