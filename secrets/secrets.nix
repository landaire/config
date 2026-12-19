# Recipients of each secret, read by the agenix CLI. After changing a
# recipient list, run `agenix --rekey` from this directory.
let
  keys = import ../keys.nix;

  # Berkeley Mono is licensed per person. Every host except junction installs it;
  # see modules/fonts.mod.nix and modules/richese-switch.mod.nix.
  fontRecipients = keys.users ++ builtins.attrValues (removeAttrs keys.hosts ["junction"]);
  font = name: {
    name = "fonts/${name}.age";
    value.publicKeys = fontRecipients;
  };
in
  {
    "dzdb-binaryninja-license.age".publicKeys = keys.users ++ [keys.hosts.junction];
    "dzdb-history-s3.age".publicKeys = keys.users ++ [keys.hosts.junction];
    "dzdb-steam-tokens.age".publicKeys = keys.users ++ [keys.hosts.junction];
    "lume-relay-apns-ids.age".publicKeys = keys.users ++ [keys.hosts.junction];
    "lume-relay-apns-key.age".publicKeys = keys.users ++ [keys.hosts.junction];
    "lume-relay-state-key.age".publicKeys = keys.users ++ [keys.hosts.junction];
    "poseidon-discord-token.age".publicKeys = keys.users ++ [keys.hosts.junction];
    "poseidon-twitch-client-secret.age".publicKeys = keys.users ++ [keys.hosts.junction];
    "radicle-github-token.age".publicKeys = keys.users ++ [keys.hosts.junction];
    "radicle-landaire-contrib-token.age".publicKeys = keys.users ++ [keys.hosts.junction];
    "radicle-private-repo-dids.age".publicKeys = keys.users ++ [keys.hosts.junction];
    "radicle-identities/caladan.age".publicKeys = keys.users ++ [keys.hosts.caladan];
    "radicle-identities/caladan.pub.age".publicKeys = keys.users ++ [keys.hosts.caladan];
    "radicle-nodes.json.age".publicKeys = keys.users ++ [
      keys.hosts.caladan
      keys.hosts.rossak
    ];
    "spotify-playlist-config.age".publicKeys = keys.users ++ [keys.hosts.junction];
    "spotify-playlist-session.age".publicKeys = keys.users ++ [keys.hosts.junction];
  }
  // builtins.listToAttrs (
    map font [
      "BerkeleyMono-Regular.otf"
      "BerkeleyMono-Bold.otf"
      "BerkeleyMono-Oblique.otf"
      "BerkeleyMono-Bold-Oblique.otf"
    ]
  )
