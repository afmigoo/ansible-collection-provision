# Changelog

## 1.0.0-rc.3

- `files`, `agent_sandbox`, `opencode_sandbox` and `vagrant` no longer follow symlinks that a user or the agent planted
  in their home and that made root change or write files elsewhere; they fail instead. Links in `files_list` paths that
  stay within the home still work.
- `opencode_sandbox`: verification no longer prints `opencode.json`, which may hold API keys. If you verified with `-v`,
  or it failed on a broken config, the keys may be in your logs.
- `agent_sandbox` generates the SSH key with `ssh-keygen` as the agent; `community.crypto` is no longer a dependency.

## 1.0.0-rc.2

- Alpine support, new in 1.0.0-rc.1, is removed: the collection supports Debian (12, 13) and Ubuntu (24.04, 26.04)
  only, and every role that changes packages or services fails on another OS family. Nothing cleans up an Alpine host
  that rc.1 set up.
- `base_packages`, every `base_packages__<name>` and `podman_packages` are plain lists again, as in 0.6.0
  (`base_packages__agent: [fish]`); rc.1's dicts by OS family no longer work. The roles install with `apt` again;
  those that refresh its cache (all but `harden`, which leaves that to `base`) do so when it is older than an hour.
- `base`: the handler is called `Update GRUB` again.
- `claude_sandbox` checks for a symlink at `~/.claude` before it changes anything, so also in runs with only some of its
  tags (rc.1 checked it in the install part only), reads `settings.json` on hosts with a non-English locale, where
  rc.1 failed when the file was missing, and no longer prints its content with `-v`.
- Kept from rc.1: `claude_sandbox` reads `~/.claude/settings.json` as the agent; `podman` checks the OS family first;
  Molecule's `podman-defaults` and `podman-full`, both dry-running converge first.

## 1.0.0-rc.1

- `harden` no longer uses `devsec.hardening`, which is dropped as a dependency. The role sets a smaller baseline of
  its own; reprovision hosts the devsec roles hardened, since their files (PAM, `login.defs`, limits,
  `/etc/sysctl.d/90-dev-sec.conf`, devsec's full `sshd_config`) stay behind.
  - SSH (`harden_enable_ssh`): a drop-in, `/etc/ssh/sshd_config.d/00-harden.conf`, with the `Include` of that
    directory moved before every other directive of `sshd_config`. Weak key exchanges and MACs removed from
    OpenSSH's defaults, `LoginGraceTime 30`, no agent or X11 forwarding; host keys, accepted key types and sftp are
    left as `sshd_config` has them. `harden_ssh_permit_root_login` defaults to `prohibit-password` (was `yes`) and
    no longer takes `without-password`; `harden_ssh_allow_tcp_forwarding` (default `false`) is new and
    `harden_ssh_sftp_enabled` is gone.
  - Kernel (`harden_enable_kernel` and tag `harden_kernel`, replacing `harden_enable_os` and `harden_os`):
    `/etc/sysctl.d/90-harden.conf` from `harden_sysctl` plus every `harden_sysctl__<name>` dict (merged like
    `base_packages`; replaces `harden_os_sysctl_overwrite`; keys may be globs). It sets loose reverse path filtering
    and the redirect and source-route keys on every interface (`net.ipv4.conf.*.…`); ufw applies it instead of
    `/etc/ufw/sysctl.conf` (`IPT_SYSCTL`). `/etc/modprobe.d/harden.conf` blocks `harden_kernel_blocked_modules`
    (`dccp`, `sctp`, `rds`, `tipc`). Unprivileged user namespaces, IP forwarding and IPv6 router advertisements stay
    as the distro sets them, so `harden_os_allow_userns` is gone and the `*_from_scratch` playbooks no longer set
    it. Apport is still removed on Ubuntu.
  - Automatic updates (`harden_enable_auto_updates`, tag `harden_auto_updates`, new): unattended-upgrades with the
    apt timers on.
  - IPv6 off moved to `base` (below): `harden_enable_ipv6_disable`, `harden_reboot` and the tag `harden_ipv6` are
    gone. ufw's `IPV6=` follows the running kernel.
  - Gone with devsec: PAM and password ageing, `login.defs`, auditd, SUID/SGID stripping, filesystem module
    blacklists, `/proc` hidepid, `MaxAuthTries 2`, and the workarounds for devsec (`ssh.socket`, `/var/log` mode,
    `/run/faillock`).
  - Verification checks the settings sshd takes (`sshd -T`: login options, no removed key exchange or MAC), that the
    sysctl, modprobe and apt drop-ins hold the role's lines, and the apt upgrade timer.
- `base` turns IPv6 off on the kernel command line (`base_enable_ipv6_disable`, tag `base_ipv6`, `base_reboot`),
  moved from `harden`; its verification checks that no IPv6 address is left.
- Molecule: `base` and `harden` are tested by `<role>-defaults` (required vars only) and `<role>-full` (every part
  on, options set); the harden ones dry-run converge first, and their verify also reads the running sysctls,
  modprobe, apt and the login methods the running sshd allows.

- Alpine 3.24 and 3.25 support in every role but `vagrant` (see the README's Alpine section):
  - Packages are installed with the `package` module from dicts of lists: `default` for every host, and `debian`
    (also Ubuntu) or `alpine`, the OS family in lower case, for packages named differently. `base_packages` and
    every `base_packages__<name>` are such dicts now (`base_packages__agent: {default: [fish]}`; plain lists no
    longer work), merged with the lists of the same key appended, and so is `podman_packages`. The roles refresh
    the apt cache or apk index through `package` with `update_cache`, on every run (the apt-only `cache_valid_time`
    is gone): on the install task, but in `base` once before the upgrade instead.
  - `base`: IPv6 off through extlinux's `default_kernel_opts` (a run fails when the edit can't take); the
    `Update GRUB` handler is now `Update the boot loader`. With `base_reboot`, a run on a host whose running
    kernel an upgrade replaced (`base_upgrade` or harden's nightly one) reboots right away, since its modules are
    gone. Unknown keys in the
    `base_packages` dicts fail the run.
  - `harden`: ufw from the community repository and its OpenRC service; procps-ng and kmod for the sysctl and
    modprobe drop-ins; automatic updates are a daily `/etc/periodic/daily/apk-upgrade` run by crond. No DNS servers
    (no systemd-resolved). The sshd reload uses the service module (`sshd` on Alpine).
  - `podman`: the `cgroups` service at boot and the `tun` module; no lingering, and `podman_user_slice_resources`
    fails without systemd. `podman_packages` has `uidmap` under `debian` and `shadow` and `runuser` under
    `alpine`.
  - `agent_sandbox`: bash and runuser, and `~/.local/bin` on the login PATH through `/etc/profile.d/local-bin.sh`
    (every user's, when the directory exists, as Debian's stock `~/.profile` has it). Its verification checks the
    PATH of `<shell> --login`, since Alpine's bash doesn't read the profile files for the non-interactive login shell
    `runuser -l -c` starts.
  - `claude_sandbox`: runuser, libgcc, libstdc++ and ripgrep, with `env.USE_BUILTIN_RIPGREP` `"0"` in
    `settings.json` unless `claude_sandbox_settings` sets it; with `claude_sandbox_settings` empty only that key is
    added to the file. `opencode_sandbox`: the musl build, with GNU tar for unpacking it, and runuser.
- `claude_sandbox` reads `~/.claude/settings.json` as the agent (with a timeout) instead of as root, and fails on a
  symlink at `~/.claude` instead of following it as root.
- Molecule: Alpine 3.24 (boxomatic's box) is a fifth platform in every scenario but `vagrant` and `podman-full`.
  `podman` is tested by `podman-defaults` and `podman-full` (with `user.slice` resources, systemd platforms only),
  both dry-running converge first.

## 0.6.0

- Removed the `podman_lab` playbook.
- `podman`: opt-in resource limits on `user.slice` (all users, so all rootless containers).
  `podman_user_slice_resources` (keys `memory_low`, `memory_high`, `memory_max`, `cpu_weight`, `cpu_quota`,
  `tasks_max`) becomes a drop-in on `user.slice`
  (`/etc/systemd/system/user.slice.d/50-podman-resources.conf`, tag `podman_slices`); empty (the default) removes
  it. No other slice is touched. After the daemon-reload a no-op `systemd-run --slice=user.slice` makes systemd write
  the values to the slice's cgroup (a reload alone doesn't for an active slice). Verification checks the values
  systemd reports, the cgroup files, and that each rootless user's
  `user@<uid>.service` has the memory, cpu and pids controllers. The README explains how this fits with
  `afmigoo.selfhosted`'s per-container and per-app limits.
- Development: tested with ansible-lint and molecule 26.11.1. Dependabot opens one weekly pull request for the pip
  packages and the actions together and skips patch-only bumps (security updates still come).

## 0.5.0

`agent_sandbox` no longer carries the owner's personal setup. It is split into a minimal base and one role
per agent, and everything personal (rules, memories, skills, configs, extra tools) is now set through variables.

- `agent_sandbox` sets up only what all agents share: the agent user with a private home, rootless podman
  (`agent_sandbox_enable_podman`, new), the git SSH key, and the shared context in `~/.agents/`: `AGENTS.md`,
  `skills/` (`agent_sandbox_skills`, from a directory on the control machine or a git repository, mirrored) and
  `commands/` (`agent_sandbox_commands`). `agent_sandbox_files` puts any other file in the agent home through the
  `files` role.
  - `AGENTS.md` defaults to a short note for the agents (host, user, what the role set up), overwritten on every
    run. An `agent_sandbox_files` entry with dest `.agents/AGENTS.md` replaces it; `--skip-tags
    agent_sandbox_agents_md` leaves the file alone.
  - The login shell is `agent_sandbox_shell`, default `/bin/bash` (was fish). `~/.local/bin` is on the PATH of bash
    (the stock `~/.profile`) and fish (a conf.d snippet).
  - It installs only git, ca-certificates, openssh-client and rsync (no more acl). The other tools (fish, tmux, vim,
    jq, ripgrep, gh, glab, age, pipx, ...) go in a `base_packages__<name>` list, e.g. `base_packages__agent`.
  - It no longer resets the agent's groups and adds none, and it doesn't check for sudo rights: grant or withhold
    them yourself.
  - The git SSH key is generated with `community.crypto.openssh_keypair` (new dependency) and never regenerated.
    Skills (git checkouts and copies of local directories) are staged as root under
    `/var/cache/afmigoo.provision/agent_sandbox/<user>/skills/`, readable but not writable by the agent, and the
    agent mirrors them into `~/.agents/skills` itself.
- No role uses `become`/`become_user` any more: the play provides root, files get their owner with `owner`/`group`,
  and commands that must run as a user (claude, opencode, podman and vagrant probes) go through `runuser`.
- `podman`: `podman_packages` no longer includes `acl`, which only let Ansible become the rootless users.
- New role `claude_sandbox`: installs Claude Code (`claude_sandbox_version`, also `latest`), writes
  `~/.claude/settings.json` from `claude_sandbox_settings` (no default content), links `~/.claude/CLAUDE.md`,
  `~/.claude/skills` and `~/.claude/commands` to `~/.agents`, and installs `claude_sandbox_marketplaces` and
  `claude_sandbox_plugins` with `claude plugin`.
- New role `opencode_sandbox`: installs opencode (`opencode_sandbox_version`), writes
  `~/.config/opencode/opencode.json` from `opencode_sandbox_config` (no default content) and links
  `~/.config/opencode/AGENTS.md` and `~/.config/opencode/commands` to `~/.agents` (opencode reads `~/.agents/skills`
  itself). Its verification asks opencode which skills and commands it loads.
- New role `vagrant`: the former `agent_sandbox_enable_vagrant`, for any `vagrant_users`, each in their own libvirt
  session (`qemu:///session`).
- Playbooks: `agent_sandbox` is gone. `claude_sandbox` and `opencode_sandbox` run agent_sandbox and one agent on a
  prepared host; `claude_sandbox_from_scratch` and `opencode_sandbox_from_scratch` add base, harden and files for a
  fresh host. `verify` covers the new roles.
- `files`: sops support is gone, and with it the `community.sops` dependency. `src` and `template` must be files on
  the control machine, and `dest` a normalized path (no trailing slash, `//`, `.` or `..`).
- `files`: an entry can be a `template` (rendered on the control machine, plain or vault-encrypted) or inline `content`
  instead of `src`; `create_dirs` (with `dir_mode`) creates missing directories. Every `files_list__<name>` list is
  added to `files_list` (merged with `community.general.merge_variables`, in name order after `files_list`); of the
  entries with the same `dest` the last one wins as a whole (it was an error). `files_list_merge: false` leaves the
  `files_list__<name>` lists out; `agent_sandbox` sets it when it runs the role with its own list.
- `base`: every `base_packages__<name>` list is installed together with `base_packages` (merged the same way), so
  roles and inventory groups can add packages without restating the defaults.
- `base` and `harden`: the systemd-resolved DNS drop-in moved from base to harden (`harden_enable_dns`,
  `harden_dns_servers`, tag `harden_dns`); harden's verification checks name resolution.

## 0.4.1

- `agent_sandbox`: Claude Code no longer adds the claude.ai session link (the `Claude-Session` trailer and the PR-body
  link) to commits and pull requests (`attribution.sessionUrl: false`), nor the `Co-Authored-By: Claude` trailer to
  commits (`attribution.commit: ""`).

## 0.4.0

- `agent_sandbox`: the Ansible role conventions are installed as the `ansible-roles` skill in
  `~/.claude/skills/` (Claude Code and opencode both read it) and overwritten on every run, instead of being seeded
  once as the `ansible/role-conventions.md` memory. Existing VMs keep the old memory file until it is deleted.

## 0.3.1

- `files`: with sops-encrypted sources it checks that the `sops` binary is on the control machine first and fails
  with "install the sops binary" instead of the lookup's "No such file or directory: 'sops'".

## 0.3.0

- `base` no longer removes unattended-upgrades; `base_remove_unattended_upgrades` is gone. Hosts where it was already
  removed don't get it back.
- `harden` (breaking): `harden_ufw_allowed_ports` entries are mappings with `port`, `proto` (`tcp`, `udp` or `any`;
  default `tcp`) and `comment`, so a rule can be UDP or both protocols. Plain port numbers are no longer accepted:
  write `[80, 443]` as `[{port: 80}, {port: 443}]`. Rules without a comment get `harden_ufw_comment`
  ("Managed by Ansible (afmigoo.provision.harden)"), so existing rules are updated once. The verification checks that
  every listed port and protocol has a rule.
- Molecule: one scenario per role (`base`, `harden`, `podman`, `agent_sandbox`, `files`) instead of per playbook.
  Each runs its role with `import_role` and the role's test vars in `roles/<role>/vars/test.yml` (`vars_from: test`),
  then its `verification` entry point; `prepare.yml` sets up what a role expects (users for `podman`, the apt cache
  for `harden`).

## 0.2.0

- `agent_sandbox`: the agent's git SSH key is generated on the host when missing instead of being copied from the
  control machine, and its public key is printed at the end. `agent_sandbox_ssh_key_dir` is gone and runs no longer
  need a vault password. The verification checks the key.
- New role `files`: copies `files_list` from the control machine to the host. Sources may be plain, ansible-vault or
  sops-encrypted (detected by content, decrypted with `community.sops`, now a dependency). It checks sources, owners,
  groups and destination directories first, creates new files with their owner and mode before writing content, and
  never shows diffs. Every playbook runs it last and `verify` checks it; a new `files` Molecule scenario covers
  all three formats and checks the fixture contents.
- `agent_sandbox`: installs `make`, `gh`, `glab`, `age`, `python3-venv` and `pipx`, and sops from the upstream
  release binary (`agent_sandbox_enable_sops`, `agent_sandbox_sops_version`, checked against the release
  checksums). The global rules tell the agents to use pipx and project venvs for Python tools.
- `agent_sandbox_enable_vagrant` (off by default, Debian only): Vagrant with vagrant-libvirt in the agent's own libvirt
  session. The agent joins `kvm`, `qemu-bridge-helper` is setuid root (a dpkg stat override) and limited to `virbr0`,
  and `~/.vagrant.d/Vagrantfile` sets up session mode without synced folders. The verification checks the setup.

## 0.1.0

- Initial release: roles `base`, `harden`, `podman`, `agent_sandbox` and playbooks `basic_hardening`, `agent_sandbox`,
  `podman_lab`, `verify`.
- Molecule scenarios (vagrant-libvirt) for every playbook: converge, idempotence, verify.
- Makefile with development shortcuts.
- `harden` applies `devsec.hardening.os_hardening` (`harden_enable_os`); requires devsec.hardening 11.
- `podman` verification can run a throwaway container (`podman_verify_image`).
- `agent_sandbox`: the agent user has no sudo.
- `harden`: `harden_os_allow_userns` and `harden_os_sysctl_overwrite`; rootless podman needs the former.
- Ubuntu 24.04 and 26.04 support, tested with Molecule alongside Debian 12 and 13.
- `harden`: works around devsec ssh_hardening leaving sshd stopped on Ubuntu (dev-sec/ansible-collection-hardening#941),
  enables `ufw.service` at boot, removes apport on Ubuntu, and keeps `/var/log` and `/run/faillock` stable across reboots.
- GitHub Actions CI: ansible-lint, a build and install check, gitleaks, actionlint and zizmor. Collections are pinned in
  `requirements.yml`; Dependabot updates the pip packages and actions.
