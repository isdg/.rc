DEBIAN VM (LIMA)
================

A persistent Debian 13 VM with this repo bootstrapped inside, the same on
every Mac: debian.yaml pins the image and resources, and its first boot
clones .rc and runs boot.sh --level=3. Nothing here runs from the Mac's
own bootstrap; you launch it by hand.

Inside, you are isg with passwordless sudo, your home is /home/isg.guest
(Lima's naming), and the machine names itself isg-debian-<postfix>-<hex>:
like any bootstrapped box, plus the first 4 characters of its
~/.config/isg/machine_id, so VMs sharing a postfix stay apart.


-------------------------------------------------------------------------------
PREREQUISITES
-------------------------------------------------------------------------------

Lima, which the Brewfile already installs (with colima):

    > limactl --version

-------------------------------------------------------------------------------
CREATE AND START
-------------------------------------------------------------------------------

    > limactl start --name=debian --timeout=40m \
        --param Postfix="$(cat ~/.config/isg/postfix)" \
        ~/.rc/lima/debian.yaml

  - --name=debian: Lima's instance name (limactl shell debian).
  - --timeout=40m: limactl start waits for the first-boot bootstrap. Level
    3 took about 5 minutes on an M5 Pro, but a slow network can push it
    past Lima's default 10. A timeout only stops the waiting; the VM keeps
    going.
  - --param Postfix=...: names the VM after this Mac (isg-debian-sigma-7c1e
    on sigma). Leave it out for a random Greek letter.

Other parameters, with their defaults:

    Level       3                   boot.sh --level inside the VM
    Postfix     empty (random)      the hostname's word
    Repo        GitHub's isdg/.rc   what to clone (see below)

Repo also takes a path under the Mac home, which the VM sees mounted:
--param Repo=$HOME/.rc bootstraps from commits you have not pushed.

Follow the first boot from another terminal:

    > limactl shell debian sudo tail -f /var/log/cloud-init-output.log

-------------------------------------------------------------------------------
DAILY USE
-------------------------------------------------------------------------------

    > limactl shell debian            # a shell inside (zsh, your setup)
    > limactl list                    # instances and their state
    > limactl stop debian             # clean shutdown; the disk stays
    > limactl start debian            # boot again: no bootstrap, seconds

Plain ssh works too, with your agent forwarded:

    > ssh -F ~/.lima/debian/ssh.config lima-debian

Ports a program opens inside the VM are forwarded to localhost on the Mac
automatically. The Mac home is mounted read-only at its usual path
(/Users/isg).

boot.sh --ensure inside reports what the VM lacks on purpose: no Go or
Rust, so no hr, plc, oui, rcd, omni or obp.

-------------------------------------------------------------------------------
UPDATING THE SETUP INSIDE
-------------------------------------------------------------------------------

The bootstrap runs once, on the first boot. Afterwards, as on any machine:

    > cd ~/.rc && git pull && .rc/boot.sh

-------------------------------------------------------------------------------
CLONING A VM
-------------------------------------------------------------------------------

limactl clone copies the disk, machine_id included, so the copy keeps the
original's hostname and ~/.rcstate slot. Inside the copy, give it its own:

    > rm ~/.config/isg/machine_id && ~/.rc/.rc/boot.sh

-------------------------------------------------------------------------------
START FROM SCRATCH
-------------------------------------------------------------------------------

    > limactl delete --force debian

then create it again. Work you keep inside the VM goes with it, so keep it
in git.


NIXOS VM (LIMA)
===============

A persistent NixOS VM beside the Debian one. Its disk is installed the way
a real machine is: lima/nixos_install.sh boots the official minimal ISO in
QEMU and types the install on its serial console (partition, then
nixos-install from the flake in nixos/). Lima then boots a copy of that
disk; nixos/lima.nix is the guest side Lima needs, without cloud-init.

-------------------------------------------------------------------------------
INSTALL THE BASE DISK (ONCE)
-------------------------------------------------------------------------------

    > ~/.rc/lima/nixos_install.sh

  - Writes ~/.cache/rc/nixos/base-<arch>.qcow2; the ISO is cached and
    checked there too. About 15 minutes, most of it the download.
  - Installs GitHub's main. Another branch, pushed:
        RC_FLAKE='github:isdg/.rc/<branch>?dir=nixos' lima/nixos_install.sh
  - To install again, delete the disk first. Instances already made from it
    keep their own copy.

-------------------------------------------------------------------------------
CREATE, START, USE
-------------------------------------------------------------------------------

The integrated VM mounts the Mac home read-only and forwards the SSH agent.
Keep both YAML files together. nixos.yaml inherits the isolated template
and adds these two settings.

    > limactl start --name=nixos --timeout=40m \
        --param Postfix="$(cat ~/.config/isg/postfix)" \
        ~/.rc/lima/nixos.yaml
    > limactl shell nixos

For a separate persistent disk with no host mounts or forwarded agent:

    > limactl start --name=nixos-persistent-isolated --timeout=60m \
        ~/.rc/lima/nixos-persistent-isolated.yaml
    > limactl shell nixos-persistent-isolated
    > limactl stop nixos-persistent-isolated
    > limactl start nixos-persistent-isolated

Both use the same base disk, isg account, passwordless sudo and standard
Lima networking. Level, Postfix and Repo work as for Debian. The isolated
guest needs a Repo it can reach itself. The default HTTPS clone works
without a key. Give private projects their own credentials in the guest.

On first boot, boot.sh switches the system to the flake's VM host at HEAD
before linking dotfiles. To verify the setup and later update it, run
these inside the guest:

    > cd ~/.rc
    > .rc/boot.sh --ensure
    > git pull --ff-only && .rc/boot.sh

If you use Lima's global defaults or overrides, check the effective
settings before starting. Global mounts can add host directories and
overrides can enable agent forwarding.

    > limactl validate --fill ~/.rc/lima/nixos-persistent-isolated.yaml

Look for no entries under mounts and forwardAgent set to false.

-------------------------------------------------------------------------------
SAME SETUP
-------------------------------------------------------------------------------

The system is a function of the commit. boot.sh --ensure fails when the
running system is not the one HEAD builds, or when packages were installed
beside the flake (nix profile). After a git pull, run boot.sh to switch.

Uncommitted changes only warn: Claude and Codex write to their linked
configs, Claude on its very first run. Commit them and run boot.sh, or
drop them with git restore. Two VMs on one clean commit report the same
path:

    > readlink /run/current-system

-------------------------------------------------------------------------------
NIXOS VM PROFILES
-------------------------------------------------------------------------------

Both persistent profiles are available. The integrated instance keeps the
short name nixos. The impermanent and image rows are proposed designs.

Profile names follow nixos-<lifecycle>-<integration>. The choice of VM
manager (Lima or microvm.nix) is independent of the name.

    Lifecycle      Integrated                      Isolated
    persistent     nixos-persistent-integrated     nixos-persistent-isolated
    impermanent    nixos-impermanent-integrated    nixos-impermanent-isolated
    image          nixos-image-integrated          nixos-image-isolated

The lifecycle determines where you update NixOS and what survives.

    persistent     Rebuild inside the guest. The entire guest disk survives
                   a reboot.
    impermanent    Rebuild inside the guest. Each boot starts with a fresh
                   root filesystem. Only designated paths persist.
    image          Build the system image on the host. Replace it to update
                   NixOS and reattach the same data volumes.

Host integration determines what the guest shares with the Mac.

    integrated     Mount the Mac home read-only and forward the SSH agent.
    isolated       Keep files and credentials in the guest. Clone .rc from
                   Git instead of passing Repo=$HOME/.rc.

Here, isolated describes file and credential sharing only. It makes no
guarantee about network isolation or whether remote access is detectable.

Run lima/nixos_isolated_test.sh on the Mac after installing the base disk.
It boots a disposable VM, checks the public clone, copies the committed
HEAD as a Git bundle and checks the guest again after a restart.
