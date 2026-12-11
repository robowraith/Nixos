_: {
  programs.direnv = {
    enable = true;
    # Caches `use flake` shells and GC-roots them in .direnv/, so a nix GC
    # cannot delete the dev shell (and the git hooks pointing into it)
    nix-direnv.enable = true;
  };
}
