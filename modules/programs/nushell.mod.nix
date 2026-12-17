{
  flake.homeModules.nushell = { config, ... }: {
    programs.nushell = {
      enable = true;

      extraConfig = /* nu */ ''
        # cargo install puts binaries in $CARGO_HOME/bin (see use-xdg-dirs).
        $env.PATH = $env.PATH | prepend "${config.xdg.data.directory}/cargo/bin"

        let radicle_nodes_path = $env.HOME | path join ".config" "radicle" "nodes.json"
        if ($radicle_nodes_path | path exists) {
          $env.RADICLE_NODES = open $radicle_nodes_path
        }

        def radicle-node [name: string]: nothing -> record {
          let nodes = $env.RADICLE_NODES? | default {}
          let node = $nodes | get --optional $name
          if $node == null {
            error make {msg: $"unknown Radicle node: ($name)"}
          }
          $node
        }

        def "rad-node connect" [name: string] {
          let node = radicle-node $name
          ^rad node connect $"($node.nid)@($node.address)"
        }

        def "rad-node inventory" [name: string] {
          let node = radicle-node $name
          ^rad node inventory --nid $node.nid
        }

        def "rad-node clone" [name: string, rid: string, ...args: string] {
          let node = radicle-node $name
          let signed_refs = $node | get --optional signed_refs_feature_level
          let signed_refs_args = if $signed_refs == null {
            []
          } else {
            ["--signed-refs-feature-level" $signed_refs]
          }
          ^rad clone ...$signed_refs_args --seed $node.nid $rid ...$args
        }

        # Hash every file under a directory with SHA-256.
        #
        # Paths are relative to the directory. Symbolic links are skipped.
        # Each file is read into memory before hashing.
        @example "Hash a directory" { hash-tree ~/Downloads/game }
        def hash-tree [
          dir: path # Directory to hash recursively
        ]: nothing -> table<path: string, sha256: string> {
          # Canonical root so glob results share its prefix through symlinks.
          let root = $dir | path expand
          cd $root
          glob **/* --no-dir --no-symlink
          | par-each {|file|
              {
                path: ($file | path relative-to $root)
                sha256: (open --raw $file | hash sha256)
              }
            }
          | sort-by path
        }

        # Compare two directory trees by SHA-256 file hash.
        #
        # Lists files whose contents differ and files present in only one
        # tree. Symbolic links and empty directories are not compared.
        @example "Compare two copies of a directory" { diff-trees ~/backup/game ~/Downloads/game }
        def diff-trees [
          left: path # First directory
          right: path # Second directory
        ]: nothing -> table<path: string, status: string, left: string, right: string> {
          # Distinct column names: join only suffixes collisions when both
          # sides have rows, and an empty side contributes no columns.
          hash-tree $left | rename --column {sha256: left}
          | join --outer (hash-tree $right | rename --column {sha256: right}) path
          | where {|row| $row.left? != $row.right? }
          | each {|row|
              {
                path: $row.path
                status: (
                  if $row.left? == null { "right only" }
                  else if $row.right? == null { "left only" }
                  else { "differs" }
                )
                left: $row.left?
                right: $row.right?
              }
            }
          | sort-by path
        }

        ^ssh-agent -c
         | lines
         | first 2
         | parse "setenv {name} {value};"
         | transpose -r
         | into record
         | load-env
      '';

      settings = {
        show_banner = false;
        edit_mode = "vi";
        filesize.unit = "binary";
        cursor_shape = {
          emacs = "blink_line";
          vi_insert = "blink_line";
          vi_normal = "blink_block";
        };
      };
    };
  };
}
