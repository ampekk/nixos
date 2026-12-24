# STUB FILE — DO NOT INSTALL WITH THIS VERSION.
#
# On the target machine this file is replaced by the real one generated with
# `nixos-generate-config --root /mnt` (correct filesystem UUIDs, AMD microcode,
# kernel modules for the actual disks). See INSTALL.txt, steps 4-6.
#
# The stub exists only so the flake evaluates cleanly on other machines
# (e.g. `nix flake check` before install day). The dummy root filesystem
# below satisfies NixOS assertions during evaluation ONLY — the zero UUID
# does not exist on any disk, and real installs always replace this file
# with the generated one first (see INSTALL.txt).
{ ... }:
{
  fileSystems."/" = {
    device = "/dev/disk-by-uuid/00000000-0000-0000-0000-000000000000";
    fsType = "ext4";
  };
}
