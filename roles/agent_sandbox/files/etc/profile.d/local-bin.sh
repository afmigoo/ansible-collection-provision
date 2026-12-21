# Managed by Ansible (afmigoo.provision.agent_sandbox), local changes will be overwritten
# ~/.local/bin on the PATH of login shells, as Debian's stock ~/.profile puts it there
if [ -d "$HOME/.local/bin" ]; then
  case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) PATH="$HOME/.local/bin:$PATH" ;;
  esac
fi
