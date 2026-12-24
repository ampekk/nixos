# nixos — NixOS config for Lenovo Legion

Flake-based, single-host NixOS configuration. Clone it into `/etc/nixos`
on the target and rebuild with `nixos-rebuild switch --flake /etc/nixos#legion`
(or just `nh os switch`, which is preconfigured). Installation from the
minimal ISO is documented step-by-step in **`INSTALL.txt`** (plain text,
readable inside the booted ISO).

> **First install?** Read `INSTALL.txt`, not this file. This README is the
> long-term context/decision log for humans and future agents.

## Target machine (verified from the running system, not guessed)

| Component | Detail |
|---|---|
| Laptop | Lenovo Legion, hostname `legion`, user `ampekk` |
| CPU | AMD Ryzen 5 4600H (Renoir/Cezanne, 6c/12t, Radeon iGPU present in silicon) |
| GPU | NVIDIA TU106M GeForce RTX 2060 Mobile (Turing, rev a1) — the *only* VGA device in `lspci` |
| Firmware GPU mode | **Lenovo Hybrid Mode OFF** (dGPU-only). This is load-bearing: see below |
| Wi-Fi | Intel Wi-Fi 6 AX200 (`iwlwifi`, needs redistributable firmware) |
| Ethernet | Realtek RTL8111/8168 (`r8169`, in-tree) |
| Storage | **Two** NVMe drives: SK hynix BC511 (`02:00.0`) and Phison PS5013-E13 (`05:00.0`). Target disk is chosen manually at install; never assume `nvme0n1` |
| Audio | AMD Renoir ACP/HD Audio + NVIDIA TU106 HDA |

## Why the NVIDIA config looks the way it does

Hybrid Mode OFF ⇒ no AMD VGA ⇒ dGPU-only ⇒ `hardware.nvidia` with
modesetting + **open** kernel modules (valid for RTX 20xx/Turing+) +
production package, and deliberately **no `hardware.nvidia.prime.*`**
offload bus IDs (there is no iGPU bus to reference; inventing IDs would
break evaluation/boot).

⚠️ If Hybrid Mode is ever switched ON in Lenovo firmware/Vantage, an AMD
VGA appears in `lspci` and this config must gain PRIME offload entries
(AMD + NVIDIA bus IDs from `lspci`, `prime.offload.enable`) — expect
graphics breakage until then. The BIOS setting is part of the machine
definition; `INSTALL.txt` requires checking it.

## Layout

```
flake.nix                    # nixos-26.11 input -> nixosConfigurations.legion
flake.lock                   # pin; update deliberately in its own commit
configuration.nix            # ALL system config (intentionally flat/minimal)
hardware-configuration.nix   # generated on target; tracked in git (UUIDs are not secrets in this repo's threat model)
INSTALL.txt                  # minimal-ISO install runbook (plain text)
README.md                    # this file
```

No `modules/`, `hosts/`, or home-manager yet — split only when a second
host or per-user dotfiles actually appear.

## Daily workflow

```bash
cd /etc/nixos
git pull
sudo nixos-rebuild switch --flake .#legion   # or: nh os switch
```

- Upgrade nixpkgs deliberately: `nix flake update nixpkgs`, test build,
  boot the new generation from the systemd-boot menu before trusting it;
  rollback = pick the previous generation (or `sudo nixos-rebuild switch --rollback`).
- `system.stateVersion` is `"26.11"` (creation release) and must **never**
  be bumped as part of routine upgrades — it only asserts which release's
  defaults stateful data was created under.
- Channel upgrades (e.g. 26.11 → 27.05) are a separate, manual change of
  the input branch + full build test, not a casual `flake update`.

## Security invariants (do not break these)

1. **No secrets in this repo.** No passwords, password hashes, tokens,
   SSH keys, or `initialPassword`. The `ampekk` password is set
   interactively during install (`nixos-enter` → `passwd ampekk`, see
   `INSTALL.txt`) and `mutableUsers` remains enabled so it persists.
2. Repo is **public** by design (simplifies cloning from the minimal ISO
   without credentials). Committing the generated
   `hardware-configuration.nix` (disk UUIDs) and `flake.lock` back after
   install is expected and was accepted by the owner.
3. `allowUnfree = true` is global (Steam, Google Chrome, NVIDIA driver).
4. Secure Boot is **off** and systemd-boot is unsigned — fine for this
   setup; enabling Secure Boot later would require Lanzaboote, which is
   intentionally out of scope.
5. No LUKS: disk is unencrypted (explicit owner decision).

## Verified package/option quirks for nixos-26.11 (checked Dec 2026)

These were verified against the pinned branch before writing the config;
re-check before assuming they still hold after a channel upgrade:

- `services.flatpak.remotes` **does not exist** (26.11 and master) →
  Flathub is registered via a `systemd.services.flatpak-repo` oneshot
  service in `configuration.nix`. Replace if the option ever lands.
  The retry loop in that unit is load-bearing: `nm-online -s` fires
  before DHCP/DNS are usable (first boot: DNS failure 2s before eno1
  got its IPv4), so a single attempt left the unit failed and Flathub
  absent. Don't simplify it back to one `remote-add` call.
- AppImage manager attr is **`gearlever`** (no hyphen): `pkgs.gearlever`.
- `umu-run` is provided by **`pkgs.umu-launcher`**.
- Nerd Font attr is **`pkgs.nerd-fonts.jetbrains-mono`** (set-valued
  `nerd-fonts.*` in all-packages), not the old `jetbrains-mono-nerd`.
- `nvidia-vaapi-driver` exists (legacy path
  `pkgs/development/libraries/nvidia-vaapi-driver`).
- `programs.appimage.binfmt` exists; `services.xserver.xkb.layout` is
  still the right knob in 26.11 (alongside `console.keyMap`).
- `boot.loader.systemd-boot.configurationLimit` exists (set to 10).
- `programs.steam` already defaults `hardware.steam-hardware.enable`
  on; it is set explicitly anyway for durability.
- `programs.nh.flake = "/etc/nixos"` is what makes bare `nh os switch` work.
- `virtualisation.libvirtd.qemu.ovmf` was **removed** in 26.11 (all OVMF
  firmware ships with QEMU by default) — don't re-add it.
- `programs.hunspell` does **not** exist; Polish dictionary is just the
  `hunspellDicts.pl_PL` package in the system profile.
- `services.btrfs.autoScrub` is enabled *conditionally* on the generated
  root `fsType == "btrfs"` — unconditional enable fails an assertion on
  ext4 roots, and partitioning/filesystem choice stays flexible.
- The stub `hardware-configuration.nix` contains a dummy zero-UUID ext4
  root purely so `nix flake check` passes pre-install. It must always be
  replaced by the generated file before `nixos-install` (INSTALL.txt).

## Software/service summary (all owner-approved, Dec 2026)

KDE Plasma 6 + SDDM; KDE app set (Dolphin, Konsole, Kate, Gwenview,
Okular, Spectacle, Ark, Partition Manager, Filelight, KDE Connect,
KCalc); **kde-material-you-colors** (Material You themes generated from
the wallpaper — add its Plasma widget to the desktop and enable
autostart after install); Steam + GameMode + MangoHud + controllers; Google Chrome;
`umu-launcher`; GNOME Disks (needs `udisks2`); Gear Lever + AppImage
binfmt; OpenCode desktop client + CLI; Flatpak (enabled on purpose, Flathub pre-registered); `btop`,
`fastfetch`, `lm_sensors` (`sensors` CLI for k10temp/NVMe temps), `nh`, `git`, `gh`, **nano** (owner dislikes vim/neovim —
do not add them as the default editor), `wget`, `pciutils`, `usbutils`.

Services: NetworkManager, PipeWire (+rtkit), Bluetooth, CUPS printing
(no vendor drivers yet), Avahi, fwupd, gvfs, power-profiles-daemon
(**not** TLP — they conflict), Btrfs autoScrub (Btrfs roots only), libvirt/QEMU,
zramSwap, Polish hunspell, weekly GC keeping 30 days.

Owner handles backups personally — no backup timer in this config;
don't add restic/borg jobs without asking.

## Deferred / known-open items

- **Partitioning is manual and flexible** (owner's choice). Hard
  requirements only: root filesystem mounted at `/mnt`, ESP (FAT32)
  mounted at `/mnt/boot` for systemd-boot. Everything else (disk choice
  among the two NVMe drives, ESP size, Btrfs subvolumes vs ext4,
  compression) is captured afterwards by the generated
  `hardware-configuration.nix`.
- **Hibernation unsupported** (zram only ⇒ suspend-to-RAM). Real
  hibernation needs a swap partition/file sized ≥ RAM + resume offsets.
- **Printer drivers**: model unknown; network IPP-Everywhere printers
  should work driverless. Add `gutenprint`/`hplip` to
  `services.printing.drivers` once known.
- **Shell**: bash (owner's current shell). fish/zsh is a later rebuild.
- **Lenovo battery charge-limit / fan control**: needs out-of-tree
  Legion kernel module — skipped deliberately (kernel-breakage risk).
- **NVIDIA VAAPI**: driver + env baked in, but per-app enablement
  (Chrome flags, `vainfo`) is a post-install test, not config-complete.
- **Dual-boot**: config assumes single-boot NixOS. If Windows stays on
  the second NVMe, its boot entry needs manual handling.
- **Electron/Chromium native Wayland (optional trial)**: nixpkgs wrappers
  (e.g. `opencode-desktop`, Chrome) honor `NIXOS_OZONE_WAYLAND=1` to run
  natively on Wayland instead of XWayland (sharper at fractional scaling).
  Downsides are app-specific: screen-share portal picker bugs in some
  Electron apps, server-side decoration differences, VAAPI path changes,
  and — if set globally — it flips *every* wrapped Electron app at once.
  Deliberately **not** set globally in `configuration.nix` yet. Post-install
  test first per app (`NIXOS_OZONE_WAYLAND=1 opencode-desktop`); only if
  it behaves, add `environment.sessionVariables.NIXOS_OZONE_WAYLAND = "1";`.

## Post-install verification checklist

```bash
lspci | grep -i vga        # expect ONLY the RTX 2060 (Hybrid Mode off)
nvidia-smi                 # driver loaded, GPU visible
sensors                    # k10temp + lm-sensors readings
nmcli device status        # AX200 Wi-Fi associated
flatpak remotes            # expect: flathub
systemctl status flatpak-repo
virsh list --all           # libvirtd alive (empty list is fine)
# In KDE: Steam launches a game (vm.max_map_count), Gear Lever opens an
# .AppImage, Chrome plays a video (check chrome://media-internals for VAAPI)
```

## Troubleshooting entry points

- **Black screen after install**: check Hybrid Mode didn't flip on
  (BIOS/Vantage), Secure Boot is off, and `journalctl -b -1` /
  `nvidia-smi` from a TTY. PRIME stanza needed if iGPU reappears.
- **Wi-Fi missing**: AX200 needs `hardware.enableRedistributableFirmware`
  (present) — check `journalctl -k | grep iwlwifi`.
- **ESP filling up**: `configurationLimit = 10` caps entries; also run
  the weekly GC path (`nix.gc` below) — check generations with
  `sudo nixos-rebuild list-generations`.
- **AppImage won't run**: check `programs.appimage.binfmt` is active
  (`systemctl status appimage-binfmt` style units vary by release) and
  try running via `appimage-run <file>` in a terminal for the real error.
- **Flatpak app has no network/file access**: portal check —
  `xdg.portal.extraPortals` includes the KDE portal in this config.
- **VS Code Copilot: "needs OpenSSL 3 … then restart the agent host"**:
  Copilot's bundled runtime `dlopen()`s bare-soname `libssl.so.3` /
  `libcrypto.so.3`. `programs.nix-ld.libraries` already has OpenSSL but
  doesn't apply (runtime interpreter is patched to Nix glibc, which
  ignores `NIX_LD_LIBRARY_PATH`), and `openssl` in `systemPackages`
  alone wouldn't help either (`sw/lib` isn't in ld.so's search path).
  The fix in `configuration.nix` is
  `LD_LIBRARY_PATH = lib.makeLibraryPath [ pkgs.openssl ]` in
  `environment.sessionVariables` — don't remove it. After changing it,
  fully quit and relaunch VS Code (restarting only the agent host keeps
  the old environment).
