# Lets Lima drive this system without cloud-init. On every boot Lima attaches
# a disk labelled cidata (lima.env, user-data, provision scripts, the guest
# agent) and waits for /run/lima-ssh-ready, then /run/lima-boot-done, to hold
# that boot's instance id. Without the disk (the QEMU install) all of it idles.
{ lib, pkgs, ... }:
let
  mnt = "/mnt/lima-cidata";
  # lima.env cannot be sourced: its values may hold spaces.
  readEnv = file: ''
    while read -r line; do [ -n "$line" ] && export "$line"; done < ${file}
  '';
  init = pkgs.writeShellScript "lima-init" ''
    set -eu
    ${readEnv "${mnt}/lima.env"}
    user="$LIMA_CIDATA_USER"
    home="$LIMA_CIDATA_HOME"

    id -u "$user" > /dev/null 2>&1 ||
      useradd --create-home --home-dir "$home" --uid "$LIMA_CIDATA_UID" \
        --groups wheel,users --shell "$LIMA_CIDATA_SHELL" "$user"

    # The keys are the ssh-authorized-keys list of user-data, one quoted
    # key per item; sshd also reads /etc/ssh/authorized_keys.d/<user>.
    mkdir -p -m 755 /etc/ssh/authorized_keys.d
    awk '
      /^ *ssh-authorized-keys:/ { keys = 1; next }
      keys && /^ *- / { sub(/^ *- */, ""); gsub(/"/, ""); print; next }
      { keys = 0 }
    ' ${mnt}/user-data > "/etc/ssh/authorized_keys.d/$user"
    chmod 644 "/etc/ssh/authorized_keys.d/$user"
    echo "$LIMA_CIDATA_IID" > /run/lima-ssh-ready

    # user-data's mounts: lines read [tag, mountpoint, type, "opts", ...].
    awk '
      /^mounts:/ { m = 1; next }
      /^[^ -]/ { m = 0 }
      m && /^ *- \[/ {
        sub(/^ *- \[/, ""); sub(/\] *$/, ""); gsub(/"/, "")
        split($0, f, /, */); print f[1], f[2], f[3], f[4]
      }
    ' ${mnt}/user-data | while read -r tag point type opts; do
      mkdir -p "$point"
      mountpoint -q "$point" || mount -t "$type" -o "$opts" "$tag" "$point" ||
        echo "lima-init: could not mount $tag on $point" >&2
    done

    # The Mac's zone; time.timeZone stays unset so timedatectl may set it.
    tz="$(sed -n 's/^timezone: *//p' ${mnt}/user-data)"
    [ -z "$tz" ] || timedatectl set-timezone "$tz" ||
      echo "lima-init: could not set the timezone to $tz" >&2

    mkdir -p -m 700 /run/host-services
    chown "$user" /run/host-services

    for f in ${mnt}/provision.system/*; do
      [ -e "$f" ] || continue
      "$f" || echo "lima-init: $f failed" >&2
    done
    # User provision scripts need the user's systemd, up once Lima logs in.
    if [ -d ${mnt}/provision.user ]; then
      until [ -e "/run/user/$LIMA_CIDATA_UID/systemd/private" ]; do
        sleep 2
      done
      params="$(grep -o '^PARAM_[^=]*' ${mnt}/param.env | paste -sd , -)"
      ${readEnv "${mnt}/param.env"}
      for f in ${mnt}/provision.user/*; do
        script="$home/.lima-user-script"
        install -m 755 -o "$user" "$f" "$script"
        /run/wrappers/bin/sudo -iu "$user" --preserve-env="$params" \
          XDG_RUNTIME_DIR="/run/user/$LIMA_CIDATA_UID" "$script" ||
          echo "lima-init: $f failed" >&2
        rm -f "$script"
      done
    fi

    echo "$LIMA_CIDATA_IID" > /run/lima-boot-done
  '';
in
{
  fileSystems.${mnt} = {
    device = "/dev/disk/by-label/cidata";
    fsType = "iso9660";
    options = [
      "ro" "nofail" "mode=0700" "dmode=0700" "overriderockperm" "exec" "uid=0"
    ];
  };

  # Lima's host runs its readiness checks through /bin/bash.
  systemd.tmpfiles.rules = [ "L+ /bin/bash - - - - ${pkgs.bash}/bin/bash" ];

  # lima-init adds the user at boot, so rebuilds must keep users they did
  # not declare.
  users.mutableUsers = true;
  security.sudo.wheelNeedsPassword = false;

  systemd.services.lima-init = {
    description = "Apply the Lima cidata disk";
    wantedBy = [ "multi-user.target" ];
    after = [ "local-fs.target" "network-online.target" ];
    wants = [ "network-online.target" ];
    before = [ "sshd.service" ];
    unitConfig.ConditionPathExists = "${mnt}/lima.env";
    # Its provisioning runs boot.sh, whose switch would otherwise restart
    # this very unit mid-run; a changed unit waits for the next boot.
    restartIfChanged = false;
    path = with pkgs; [
      shadow gawk gnugrep coreutils util-linux
    ];
    serviceConfig = {
      Type = "simple";
      ExecStart = init;
      RemainAfterExit = true;
    };
  };

  # The agent comes from the cidata disk, so it always matches the host's
  # Lima; nixpkgs' copy may be a release apart.
  systemd.services.lima-guestagent = {
    description = "Lima guest agent: port forwarding and events";
    wantedBy = [ "multi-user.target" ];
    after = [ "lima-init.service" ];
    unitConfig.ConditionPathExists = "${mnt}/lima-guestagent";
    path = [ pkgs.gnugrep ];
    script = ''
      ${readEnv "${mnt}/lima.env"}
      opts="--vsock-port $LIMA_CIDATA_VSOCK_PORT"
      if ${mnt}/lima-guestagent daemon --help 2>&1 |
          grep -q -- --socket-owner; then
        opts="$opts --socket-owner $LIMA_CIDATA_UID"
      fi
      exec ${mnt}/lima-guestagent daemon $opts
    '';
    serviceConfig.Restart = "on-failure";
  };
}
