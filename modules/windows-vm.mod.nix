# A Windows 11 Pro guest for testing the Windows build of xenonite. The first
# start installs Windows unattended (modules/windows-vm/autounattend.xml) from
# the ISO at /var/lib/windows-vm/install.iso, which must be copied there
# first: Microsoft's download links expire, so Nix cannot fetch it. It is the
# English x64 ISO of https://www.microsoft.com/software-download/windows11.
#
# After installation the guest's OpenSSH server accepts the keys of keys.nix
# on port 2222 of the tailnet address, as user lander. The console is on VNC
# at 127.0.0.1:5900. Deleting disk.qcow2 reinstalls on the next start.
#
# The service is not started at boot: systemctl start windows-vm.
{
  flake.nixosModules.windows-vm =
    { pkgs, lib, ... }:
    let
      inherit (lib.strings) concatLines;

      sshPort = 2222;
      cpus = 8;
      memory = "16G";
      diskSize = "256G";

      iso = {
        name = "Windows11_Client_x64_en-us_26300_9457.iso";
        sha256 = "bd4307df32bc8af33b39ccecb1174aeb345386630f89a2b86c7a4e36b55ea650";
      };

      ovmf = pkgs.OVMFFull.fd;

      openssh = pkgs.fetchurl {
        url = "https://github.com/PowerShell/Win32-OpenSSH/releases/download/10.4.0.0p1-Preview/OpenSSH-Win64-v10.4.0.0.msi";
        hash = "sha256-eI2GQ0ZKAetjZAov10b57SPRBrWpAaNfiNyM1A5Eask=";
      };

      # Windows Setup finds autounattend.xml at the root of any disc. The
      # label is how provision.ps1 finds the disc again after installation.
      configIso = pkgs.runCommand "windows-vm-config.iso" { nativeBuildInputs = [ pkgs.xorriso ]; } ''
        mkdir -p root/drivers
        cp ${./windows-vm/autounattend.xml} root/autounattend.xml
        cp ${./windows-vm/provision.ps1} root/provision.ps1
        cp ${openssh} root/${openssh.name}
        cp ${pkgs.writeText "administrators_authorized_keys" (concatLines (import ../keys.nix).users)} \
          root/administrators_authorized_keys
        cp ${pkgs.virtio-win}/amd64/w11/viostor.{cat,inf,sys} root/drivers/
        xorriso -as mkisofs -quiet -V WINVMCFG -J -joliet-long -r -o "$out" root
      '';

      start = pkgs.writeShellApplication {
        name = "windows-vm-start";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.qemu_kvm
          pkgs.socat
          pkgs.swtpm
        ];
        text = ''
          state=$STATE_DIRECTORY
          runtime=$RUNTIME_DIRECTORY
          disk=$state/disk.qcow2
          install_iso=$state/install.iso

          fresh=
          if [ ! -e "$disk" ]; then
            if [ ! -e "$install_iso" ]; then
              echo "windows-vm: $install_iso is missing: copy ${iso.name} there" >&2
              exit 1
            fi
            echo "windows-vm: verifying $install_iso"
            actual=$(sha256sum "$install_iso" | cut -d ' ' -f 1)
            if [ "$actual" != "${iso.sha256}" ]; then
              echo "windows-vm: $install_iso has SHA-256 $actual, not ${iso.sha256}" >&2
              exit 1
            fi
            qemu-img create -q -f qcow2 "$disk.new" ${diskSize}
            mv "$disk.new" "$disk"
            # A new disk needs new firmware variables, whose boot entries
            # name the old disk, and a new TPM, which holds the old
            # installation's keys.
            rm -f "$state/OVMF_VARS.fd"
            rm -rf "$state/tpm"
            fresh=1
          fi

          if [ ! -e "$state/OVMF_VARS.fd" ]; then
            install -m 600 ${ovmf}/FV/OVMF_VARS.ms.fd "$state/OVMF_VARS.fd"
          fi

          mkdir -p "$state/tpm"
          swtpm socket --tpm2 --tpmstate dir="$state/tpm" \
            --ctrl type=unixio,path="$runtime/swtpm.sock" --terminate &
          while [ ! -S "$runtime/swtpm.sock" ]; do
            sleep 0.1
          done

          cdroms=()
          if [ -e "$install_iso" ]; then
            cdroms+=(
              -drive "file=$install_iso,if=none,id=install,media=cdrom,readonly=on"
              -device "ide-cd,drive=install,bus=ide.0,bootindex=1"
            )
          fi
          cdroms+=(
            -drive "file=${configIso},if=none,id=config,media=cdrom,readonly=on"
            -device "ide-cd,drive=config,bus=ide.1"
          )

          if [ -n "$fresh" ]; then
            # The disc's boot program waits for a key before it starts Setup.
            (
              sleep 2
              for _ in $(seq 20); do
                echo "sendkey ret" | socat - "UNIX-CONNECT:$RUNTIME_DIRECTORY/monitor.sock" >/dev/null 2>&1 || true
                sleep 0.5
              done
            ) &
          fi

          exec qemu-system-x86_64 \
            -name windows-vm \
            -machine q35,accel=kvm,smm=on \
            -global driver=cfi.pflash01,property=secure,value=on \
            -drive if=pflash,format=raw,unit=0,readonly=on,file=${ovmf}/FV/OVMF_CODE.ms.fd \
            -drive "if=pflash,format=raw,unit=1,file=$state/OVMF_VARS.fd" \
            -cpu host,hv_relaxed,hv_vapic,hv_spinlocks=0x1fff,hv_time,hv_vpindex,hv_synic,hv_stimer,hv_frequencies,hv_tlbflush,hv_ipi \
            -smp ${toString cpus} \
            -m ${memory} \
            -rtc base=localtime \
            -chardev "socket,id=tpm,path=$runtime/swtpm.sock" \
            -tpmdev emulator,id=tpm,chardev=tpm \
            -device tpm-crb,tpmdev=tpm \
            -drive "file=$disk,if=none,id=disk,format=qcow2,discard=unmap,detect-zeroes=unmap" \
            -device virtio-blk-pci,drive=disk,bootindex=0 \
            "''${cdroms[@]}" \
            -netdev user,id=net,hostfwd=tcp::${toString sshPort}-:22 \
            -device e1000e,netdev=net \
            -device qemu-xhci \
            -device usb-tablet \
            -vga std \
            -display none \
            -vnc 127.0.0.1:0 \
            -monitor "unix:$RUNTIME_DIRECTORY/monitor.sock,server,nowait"
        '';
      };

      # Windows shuts down on the ACPI power button (provision.ps1). The
      # service manager kills what remains when ExecStop returns.
      stop = pkgs.writeShellApplication {
        name = "windows-vm-stop";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.socat
        ];
        text = ''
          echo system_powerdown | socat - "UNIX-CONNECT:$RUNTIME_DIRECTORY/monitor.sock" >/dev/null 2>&1 || exit 0
          while kill -0 "$MAINPID" 2>/dev/null; do
            sleep 1
          done
        '';
      };
    in
    {
      users.groups.windows-vm = { };
      users.users.windows-vm = {
        isSystemUser = true;
        group = "windows-vm";
        extraGroups = [ "kvm" ];
      };

      systemd.services.windows-vm = {
        description = "Windows 11 guest for xenonite builds";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        serviceConfig = {
          User = "windows-vm";
          Group = "windows-vm";
          ExecStart = "${start}/bin/windows-vm-start";
          ExecStop = "${stop}/bin/windows-vm-stop";
          TimeoutStopSec = "5min";
          StateDirectory = "windows-vm";
          StateDirectoryMode = "0750";
          RuntimeDirectory = "windows-vm";
          UMask = "0077";

          DeviceAllow = [ "/dev/kvm rw" ];
          NoNewPrivileges = true;
          PrivateTmp = true;
          ProtectHome = true;
          ProtectSystem = "strict";
        };
      };

      networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ sshPort ];
    };
}
