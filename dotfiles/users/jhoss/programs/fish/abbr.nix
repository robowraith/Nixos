{
  programs.fish.shellAbbrs = {
    a = "ansible";
    ai = "ansible-invetory";
    ap = "ansible-playbook";
    al = "ansible-lint";
    av = "ansible-vault";
    vw = "python3 vagrant_wrapper.py";
    yl = "yamllint";

    # Ansible devcontainer stack (broker), host side. fish expands the leading `~`.
    # ais [list | <run-id> | <session-id> | approve | reject | stop]
    ais = "~/.local/share/ansible-devcontainer/stack/broker/ansible-isolation";
    # start.sh changes into its own directory, so no `cd` is needed.
    adu = "~/.local/share/ansible-devcontainer/stack/start.sh";
    # --project-directory loads compose.yml, compose.override.yml and .env from the stack.
    ade = "docker compose --project-directory ~/.local/share/ansible-devcontainer/stack exec ansible fish";
  };
}
