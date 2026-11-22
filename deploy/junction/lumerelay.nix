# lume-relay in the `lumerelay` NixOS container. It holds the phone's Signal
# connection while lume is suspended and wakes the phone with a notification
# that carries no content. The container reaches only DNS and HTTPS. Tailnet
# clients reach its pairing and status endpoint on junction's tailnet address.
#
# The relay starts once its three secrets exist; see "lume-relay on junction"
# in the README.
lume:
{
  lib,
  ...
}:
let
  # Within 11 characters so the host-side "ve-<name>" fits in IFNAMSIZ.
  name = "lumerelay";
  network = {
    hostAddress = "10.233.5.1";
    localAddress = "10.233.5.2";
  };
  port = 8787;
  # Junction's tailnet IPv4 address. The MagicDNS name also resolves to an IPv6
  # address that is not forwarded, so the phone is given the IPv4 address
  # directly and never tries IPv6. Update it if junction rejoins the tailnet.
  tailnetAddress = "100.116.109.29";
  advertise = "${tailnetAddress}:${toString port}";
  tailnet = "100.64.0.0/10";

  secretsDir = "/var/lib/secrets/lume-relay";
  containerSecretsDir = "/run/secrets/lume-relay";
  secrets = {
    apns-key = ../../secrets/lume-relay-apns-key.age;
    apns-ids = ../../secrets/lume-relay-apns-ids.age;
    state-key = ../../secrets/lume-relay-state-key.age;
  };
  secretsPresent = lib.all builtins.pathExists (builtins.attrValues secrets);
in
{
  config = lib.mkMerge [
    {
      warnings =
        lib.optional (!secretsPresent)
          "lume-relay is off until secrets/lume-relay-{apns-key,apns-ids,state-key}.age exist. See \"lume-relay on junction\" in the README.";
    }

    (lib.mkIf secretsPresent {
      containers.${name} = {
        autoStart = true;
        privateNetwork = true;
        inherit (network) hostAddress localAddress;

        bindMounts.secrets = {
          hostPath = secretsDir;
          mountPoint = containerSecretsDir;
        };

        config = {
          imports = [ lume.nixosModules.lume-relay ];

          system.stateVersion = "26.05";

          services.lume-relay = {
            enable = true;
            settings = {
              listen = "${network.localAddress}:${toString port}";
              inherit advertise;
            };
            apnsKeyFile = "${containerSecretsDir}/apns-key";
            apnsIdsFile = "${containerSecretsDir}/apns-ids";
            stateKeyFile = "${containerSecretsDir}/state-key";
          };

          # Inbound: the endpoint from tailnet addresses only. Outbound: DNS,
          # HTTPS to Signal and APNs, and replies.
          networking.firewall = {
            extraCommands = ''
              iptables -w -A nixos-fw -p tcp -s ${tailnet} --dport ${toString port} -j nixos-fw-accept
              iptables -w -A nixos-fw -p tcp -s ${network.hostAddress} --dport ${toString port} -j nixos-fw-accept
              for cmd in iptables ip6tables; do
                $cmd -w -N lume-relay-egress 2>/dev/null || $cmd -w -F lume-relay-egress
                $cmd -w -A lume-relay-egress -o lo -j RETURN
                $cmd -w -A lume-relay-egress -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN
                $cmd -w -A lume-relay-egress -p udp --dport 53 -j RETURN
                $cmd -w -A lume-relay-egress -p tcp --dport 53 -j RETURN
                $cmd -w -A lume-relay-egress -p tcp --dport 443 -j RETURN
                $cmd -w -A lume-relay-egress -j REJECT
                $cmd -w -C OUTPUT -j lume-relay-egress 2>/dev/null || $cmd -w -I OUTPUT -j lume-relay-egress
              done
            '';
            extraStopCommands = ''
              for cmd in iptables ip6tables; do
                $cmd -w -D OUTPUT -j lume-relay-egress 2>/dev/null || true
                $cmd -w -F lume-relay-egress 2>/dev/null || true
                $cmd -w -X lume-relay-egress 2>/dev/null || true
              done
            '';
          };
        };
      };

      networking.nat = {
        enable = true;
        internalInterfaces = [ "ve-${name}" ];
        # Only connections that arrive over the tailnet for junction's tailnet
        # address reach the endpoint. Tailscale masquerades forwarded traffic,
        # so they arrive from the host's container address.
        extraCommands = ''
          iptables -w -t nat -A nixos-nat-pre -i tailscale0 -d ${tailnetAddress} -p tcp --dport ${toString port} \
            -j DNAT --to-destination ${network.localAddress}:${toString port}
        '';
      };

      # Copied rather than symlinked into /run/agenix, which the container cannot
      # see; the container bind-mounts the directory.
      age.secrets = lib.mapAttrs' (
        credential: file:
        lib.nameValuePair "lume-relay-${credential}" {
          inherit file;
          path = "${secretsDir}/${credential}";
          symlink = false;
        }
      ) secrets;
      systemd.tmpfiles.rules = [ "d ${secretsDir} 0700 root root -" ];
    })
  ];
}
