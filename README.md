# afmigoo.provision

Ansible collection to provision, set up and harden Debian (12, 13), Ubuntu
(24.04, 26.04) and Alpine (3.24, 3.25) boxes: cloud servers and local Vagrant VMs.
See [Alpine](#alpine) for what differs there.

## Contents

### Roles

| Role | What it does |
|------|--------------|
| `afmigoo.provision.base` | Waits for the host, installs base packages (`base_packages` plus every `base_packages__<name>` dict, by OS family), optionally upgrades, IPv6 off (GRUB drop-in, extlinux on Alpine; reboots) |
| `afmigoo.provision.harden` | DNS servers for systemd-resolved, hardening sysctls (`harden_sysctl` plus every `harden_sysctl__<name>` dict) and unused network protocol modules blocked, sshd with key logins only and no weak key exchanges or MACs, ufw deny-by-default with ssh and extra ports allowed, automatic updates (unattended-upgrades, a daily `apk upgrade` on Alpine) |
| `afmigoo.provision.podman` | Installs podman, gives rootless users non-overlapping subuid/subgid ranges, enables lingering; opt-in limits on `user.slice` (all users, so all rootless containers; systemd only) |
| `afmigoo.provision.agent_sandbox` | `agent` user with a private home, rootless podman, a git SSH key and the context shared by coding agents in `~/.agents` (`AGENTS.md`, skills, commands); installs no agent |
| `afmigoo.provision.claude_sandbox` | Claude Code for the agent user: pinned install, `settings.json`, plugins, links to `~/.agents` |
| `afmigoo.provision.opencode_sandbox` | opencode for the agent user: pinned binary, `opencode.json`, links to `~/.agents` |
| `afmigoo.provision.vagrant` | Vagrant without root (vagrant-libvirt in each user's libvirt session) for `vagrant_users`; Debian only |
| `afmigoo.provision.files` | Puts files on the host (`files_list` plus every `files_list__<name>` list): copied (plain or ansible-vault encrypted), rendered from templates or inline content |

Every role is opt-in: it does nothing unless `<role>_enable: true`, and has
`<role>_enable_<subsystem>` toggles for its parts. Options are documented in
each role's `meta/argument_specs.yml` (`ansible-doc -t role afmigoo.provision.<role>`).
Each role also has a `verification` entry point (`tasks_from: verification`).

`base_packages`, `harden_sysctl` and `files_list` take additions from several places: every
variable named `base_packages__<name>`, `harden_sysctl__<name>` or `files_list__<name>` (e.g. in a group's
vars) is added to them, so nobody has to restate the defaults. They are
merged with `community.general.merge_variables` in name order: the plain
variable first, then the `__<name>` ones sorted by name. `base_packages` is a dict of lists: `default` for every
host, `debian` (Debian and Ubuntu) or `alpine`, the OS family in lower case, for packages named differently there;
the lists of the same key are appended. Of `files_list` entries
with the same `dest` the last one wins as a whole. `agent_sandbox` runs the files
role with its own list and `files_list_merge: false`, so only the files role's own
run puts the `files_list__<name>` lists on the host.

```yaml
# group_vars/agents.yml
base_packages__agent:
  default: [fish, jq, ripgrep]
  debian: [bind9-dnsutils]
  alpine: [bind-tools]
files_list__agent:
  - content: "set -g mouse on\n"
    dest: /etc/tmux.conf
    mode: "0644"
```

### Playbooks

| Playbook | Roles |
|----------|-------|
| `afmigoo.provision.basic_hardening` | base, harden, files |
| `afmigoo.provision.claude_sandbox` | agent_sandbox, claude_sandbox |
| `afmigoo.provision.claude_sandbox_from_scratch` | base (with upgrade), harden, agent_sandbox, claude_sandbox, files |
| `afmigoo.provision.opencode_sandbox` | agent_sandbox, opencode_sandbox |
| `afmigoo.provision.opencode_sandbox_from_scratch` | base (with upgrade), harden, agent_sandbox, opencode_sandbox, files |
| `afmigoo.provision.verify` | verification of every role enabled for the host |

Playbook names follow one convention (shared with sibling collections):

- `<thing>` runs only the roles of that thing and expects a prepared host
  (packages, hardening and the like already done).
- `<thing>_from_scratch` is for a fresh host: base, harden and any prerequisites,
  then the same roles as `<thing>`, then files.

All playbooks target `all` unless `provision_hosts` is set. They enable their
roles with play vars, so override with `-e` (e.g. `-e harden_enable=false`).
To combine roles differently (e.g. both agents, plus `vagrant`), write a
short playbook that lists the roles you want.

## Install

```sh
ansible-galaxy collection install git+https://github.com/afmigoo/ansible-collection-provision.git
```

or in `requirements.yml`:

```yaml
collections:
  - name: https://github.com/afmigoo/ansible-collection-provision.git
    type: git
    version: main
```

Dependencies (`community.general`, `community.crypto`) are installed with it.

## Usage

### Basic hardening

```sh
ansible-playbook afmigoo.provision.basic_hardening -e '{"harden_ufw_allowed_ports": [{"port": 80}, {"port": 443}]}'
```

`harden_ufw_allowed_ports` opens extra ports besides ssh:

```yaml
harden_ufw_allowed_ports:
  - port: 443                # proto tcp, comment harden_ufw_comment
  - port: 51820
    proto: udp               # tcp (default), udp or any
    comment: WireGuard       # "" for no comment
```

A rule without its own comment gets `harden_ufw_comment` ("Managed by Ansible (afmigoo.provision.harden)").

Provisioning only adds ufw rules: a port removed from the list stays open until you delete its rule
(`ufw delete allow 51820/udp`).

The role is a small baseline of its own, not a CIS benchmark:

- **SSH**: `/etc/ssh/sshd_config.d/00-harden.conf`, which wins over `sshd_config` and later drop-ins (the role keeps
  their `Include` first in `sshd_config`). Key logins only (`harden_ssh_password_login`), root with a key only
  (`harden_ssh_permit_root_login: prohibit-password`), no TCP, agent or X11 forwarding
  (`harden_ssh_allow_tcp_forwarding`), and weak key exchanges and MACs removed from OpenSSH's defaults. Host keys,
  accepted key types and sftp stay as `sshd_config` has them.
- **Kernel**: `/etc/sysctl.d/90-harden.conf` (kernel pointers, dmesg, ptrace, unprivileged BPF, kexec, SysRq,
  protected links and files, no setuid core dumps, SYN cookies, and on every interface loose reverse path filtering
  (strict breaks VPN exit nodes and other asymmetric routes) and no redirects or source routes; see `harden_sysctl`,
  and add or change keys with `harden_sysctl__<name>` dicts, globs too) and `/etc/modprobe.d/harden.conf`, which keeps any
  user's `socket()` call from loading `dccp`, `sctp`, `rds` and `tipc` (`harden_kernel_blocked_modules`). ufw
  applies the same file when it starts instead of its own `/etc/ufw/sysctl.conf`. Unprivileged user namespaces
  (rootless podman), IP forwarding (container and libvirt networks) and IPv6 router advertisements are left alone.
  Ubuntu loses apport, which would reset `fs.suid_dumpable` at boot.
- **Automatic updates**: unattended-upgrades with the apt timers on, using the distro's origins
  (`/etc/apt/apt.conf.d/50unattended-upgrades`). On Alpine, `/etc/periodic/daily/apk-upgrade` runs
  `apk upgrade --update-cache` from crond every night, logged to syslog. Nothing reboots for a new kernel; on
  Alpine, which keeps one kernel, the running kernel's modules are gone after one, so no module loads until a reboot
  (base's next run reboots, with `base_reboot`).

### Alpine

Alpine 3.24 and 3.25 run every role but `vagrant`. What differs from Debian and Ubuntu:

- Alpine's `community` repository, which has podman, podman-compose, ufw, shadow and ripgrep, gets fixes only until
  the next stable release, so on 3.24 those packages are no longer updated since 3.25 came out. `main` gets two
  years.
- `base` turns IPv6 off through extlinux's `default_kernel_opts` (`/etc/update-extlinux.conf`, the installer's boot
  loader); on a host that boots another way set `base_enable_ipv6_disable: false`. Alpine keeps one kernel, so once
  an upgrade (`base_upgrade` or harden's nightly one) replaced it, base's next run reboots right away (with
  `base_reboot`), whatever `base_upgrade` is: the running kernel's modules are gone.
- `harden` sets no DNS servers (there is no systemd-resolved), installs `procps-ng` and `kmod` (busybox's `sysctl`
  and `modprobe` don't read the drop-ins' globs and `install` lines) and enables crond for the daily upgrade.
- `podman` enables the `cgroups` service at boot and loads `tun`, which rootless containers need. There is no
  lingering and no `user.slice`: `podman_linger` is skipped and `podman_user_slice_resources` must stay empty.
- `agent_sandbox` installs bash (the default shell) and runuser, and writes `/etc/profile.d/local-bin.sh`, which puts
  `~/.local/bin` on login shells' PATH when it exists, as Debian's stock `~/.profile` does; Alpine's `/etc/skel` is
  empty.
- `claude_sandbox` installs the musl build's libraries and ripgrep, with `USE_BUILTIN_RIPGREP=0` in `settings.json`;
  `opencode_sandbox` installs the musl build. Both install runuser.

The Molecule tests run on Alpine 3.24 only: there is no 3.25 Vagrant box yet.

### Agent sandbox

`claude_sandbox` and `opencode_sandbox` don't depend on `agent_sandbox`, but
expect its user (`agent_sandbox_user`, default `agent`) and `~/.agents`, so run
`agent_sandbox` first (the playbooks do). The agent's login shell is
`agent_sandbox_shell` (default `/bin/bash`), with `~/.local/bin` on the PATH for
bash and fish.

`agent_sandbox` installs only the packages it needs itself (git, ssh-keygen,
rsync). It adds the agent to no groups, so it has no sudo unless you grant it.
Put more tools for the agent in a `base_packages__<name>` dict,
which the `*_from_scratch` playbooks install with base:

```yaml
base_packages__agent:
  default: [fish, jq, ripgrep, make, pipx]
  debian: [gh, python3-venv]
  alpine: [github-cli]
```

The shared context in `~/.agents`: `AGENTS.md` defaults to a short note for the
agents on the host, the user and what `agent_sandbox` set up, overwritten on
every run; an `agent_sandbox_files` entry for `.agents/AGENTS.md` replaces it,
and `--skip-tags agent_sandbox_agents_md` leaves the file alone.

```yaml
# ~/.agents/skills/<name>/, mirrored: files the source doesn't have are removed
agent_sandbox_skills:
  - name: my-skill
    src: "{{ inventory_dir }}/../skills/my-skill"   # directory on the control machine
  - name: brand-guidelines
    git: https://github.com/anthropics/skills.git    # cloned on the host
    version: e4bb5d960d87126ff3b3a8af1a104b7db67560ba
    path: skills/brand-guidelines                    # subdirectory holding the skill

# ~/.agents/commands/<name>.md
agent_sandbox_commands:
  - name: remember
    content: |
      ---
      description: Save a note to memory
      ---
      Save this to ~/.agent/memories: $ARGUMENTS

# Any other files for the agent, entries as in files_list. A relative dest is under
# the agent home, owner and group default to the agent, missing directories are created
agent_sandbox_files:
  - template: "{{ inventory_dir }}/../files/AGENTS.md.j2"   # your own global rules
    dest: .agents/AGENTS.md
    mode: "0644"
  - src: "{{ inventory_dir }}/../files/memories/README.md"
    dest: .agent/memories/README.md
    mode: "0644"
```

Claude Code reads the shared context through links: `~/.claude/CLAUDE.md`,
`~/.claude/skills` and `~/.claude/commands` point into `~/.agents`. opencode
reads `~/.agents/skills` itself and gets links for `~/.config/opencode/AGENTS.md`
and `~/.config/opencode/commands`. A link is only made when its target exists, and
replaces whatever is at its path.

```yaml
claude_sandbox_version: "2.1.280"   # or latest: installed once, never upgraded by the role
claude_sandbox_settings:            # ~/.claude/settings.json; {} leaves it alone (Alpine: adds one env key)
  env:
    DISABLE_AUTOUPDATER: "1"        # keep the pinned version
claude_sandbox_marketplaces:
  - name: claude-plugins-official   # the name the marketplace declares
    source: https://github.com/anthropics/claude-plugins-official.git
claude_sandbox_plugins:
  - commit-commands@claude-plugins-official

opencode_sandbox_version: "1.18.11"
opencode_sandbox_config:            # ~/.config/opencode/opencode.json; {} leaves it alone
  $schema: https://opencode.ai/config.json
  autoupdate: false
```

The role keeps the keys `claude plugin` writes to `settings.json`.

The agent's git SSH key is generated on the host (`~agent/.ssh/id_ed25519`) when
missing and never leaves it. The run ends by printing its public key; add that
to the repos the agent should reach (e.g. as a deploy key). Re-provisioning keeps
the key; a rebuilt host gets a new one.

```sh
ansible-playbook afmigoo.provision.claude_sandbox_from_scratch -e @agent.yml
```

#### Vagrant in the sandbox

`vagrant` (Debian only, Ubuntu doesn't package Vagrant) lets
`vagrant_users` (e.g. `[agent]`) run Vagrant VMs, e.g. for Molecule,
without root: vagrant-libvirt uses each user's own libvirt session, and the VMs
join libvirt's default network (`virbr0`) through `qemu-bridge-helper`, which
becomes setuid root and may attach to `virbr0` only. The users join the `kvm`
group; synced folders are off since they need root. On a VM host this needs
nested virtualization, and the default network's 192.168.122.0/24 must not be the
host's own subnet. No playbook runs it; add it to your own after `agent_sandbox`.

### Podman resource slices

On a host that runs several rootless apps, limits come in three levels, each a
systemd cgroup further up the tree:

| Level | Where | Set by |
|-------|-------|--------|
| One container | the container's unit | `container_resources` of the container role in `afmigoo.selfhosted` |
| One app (all containers of its service user) | drop-in on `user-<uid>.slice` | `container_user_resources` in `afmigoo.selfhosted` |
| All users: every rootless container and login session (opt-in) | drop-in on `user.slice` | `podman_user_slice_resources` here |

The podman role writes the top level to
`/etc/systemd/system/user.slice.d/50-podman-resources.conf`, reloads
systemd and then starts a no-op unit in the slice (`systemd-run --slice=user.slice
--wait /bin/true`): a reload alone changes what systemd reports for an active
slice but not its cgroup files, at least on systemd 257. It touches no other slice: system
services are protected by limiting `user.slice`, not by reserving resources in `system.slice`.
This level is opt-in: `podman_user_slice_resources` is empty by default, and then the
role writes nothing (it only removes its own drop-in if an earlier run wrote one). Set it
only if you want to limit everything in `user.slice`: all rootless containers and every
user's login sessions; rootless containers can't be put in a slice of their own. It takes
the same keys as `container_resources` (example for an 8 GiB host):

```yaml
podman_user_slice_resources:
  memory_low: 2G        # MemoryLow=: bytes with K/M/G/T, 0-100% of RAM or infinity
  cpu_weight: 25        # CPUWeight=: 1-10000, systemd's default is 100
  memory_high: 6656M    # MemoryHigh=: throttled and reclaimed above this
  memory_max: 7G        # MemoryMax=: OOM-killed inside the slice above this
  # cpu_quota: 200%     # CPUQuota=: a cap even on an idle host (100% is one CPU)
  # tasks_max: 8192     # TasksMax=: a number, 0-100% or infinity
```

The role checks the values before writing them. Its verification compares them
with the slice's properties as systemd reports them (the values behind
`systemctl show`, read with `busctl`) and those with the slice's cgroup files
(`/sys/fs/cgroup/<slice>/memory.low` and so on), which the kernel enforces. It also checks
that each rootless user's `user@<uid>.service` has the `memory`, `cpu` and `pids`
controllers, which the two lower levels need (systemd delegates them by default).

How the levels interact:

- `user.slice` holds every user: the rootless apps and the admins' login sessions.
- cgroup v2 caps a child's memory protection at its parent's, so `memory_low` on
  an app's `user-<uid>.slice` protects nothing unless `user.slice` has a
  `memory_low` at least as large as the sum of the apps' own.
- `cpu_weight` only matters while CPUs are contended. `cpu_quota` caps even when
  the host is otherwise idle.

Suggested values (not defaults) for a server that idles most of the time and
runs one busy app at a time, where system services must not be throttled and
nothing outside the containers may be OOM-killed:

- No `cpu_quota` anywhere: weights only act under contention, so a busy app gets
  every core.
- `user.slice`: `cpu_weight: 25`, so system services, at the default 100, get
  four times its share under contention; `memory_max` = RAM minus about 1 to 1.5G, `memory_high` a few
  hundred MB below it, so the slice is throttled before anything is killed (this
  matters most without swap). An OOM then stays inside `user.slice` and hits a
  container. What stays outside the cap (about 1 to 1.5G) is left for system
  services.
- Admin login users also live in `user.slice` and get no protection of their own.
- `afmigoo.selfhosted` runs its `s3_mount` rclone units as system units in their
  own `selfhosted.slice`, next to `user.slice`, with its own
  limits. Leave room for it when you size the `user.slice` cap.

IO is not covered: the io controller isn't delegated to rootless users, and
`IOWeight=` on `user.slice` needs an IO scheduler that honours it, which often
isn't the case on virtio disks.

### Files

The `*_from_scratch` playbooks and `basic_hardening` end with
`afmigoo.provision.files`, which puts `files_list` and the `files_list__<name>`
lists on the host (nothing when they are empty). Each entry has exactly one of
`src` (a file copied from the control machine, plain or ansible-vault
encrypted), `template` (a Jinja template on the control machine, plain or
ansible-vault encrypted) or `content` (an inline string).

```yaml
files_list:
  - src: "{{ inventory_dir }}/../files/app.env"   # absolute path on the control machine
    dest: /etc/app/app.env                         # absolute, normalized file path (no directory or symlink); its directory must exist
    owner: root                                    # default root
    group: root                                    # default root
    mode: "0600"                                   # default 0600
  - template: "{{ inventory_dir }}/../files/app.conf.j2"
    dest: /etc/app/conf.d/app.conf
    create_dirs: true                              # create missing directories with owner, group and dir_mode
    dir_mode: "0755"                               # default 0755
  - content: "inline\n"
    dest: /etc/app/notes.txt
```

`src` and `template` have to be absolute because a collection playbook resolves
relative paths inside the installed collection. Vault-encrypted sources and
templates need a vault password (`--ask-vault-pass`). Templates are rendered
with `lstrip_blocks`. `create_dirs` only creates directories that are missing
and never changes existing ones.

- The role checks the sources, owners, groups and destination directories
  before copying, creates new files with their owner and mode before writing
  content, and never shows diffs (`--diff`), so decrypted content stays out of
  the output. If a copy fails (e.g. no vault password), the files that run
  created are removed again; files that existed before may already have their
  new content.

### Vagrant

```ruby
deb13.vm.provision "ansible" do |ansible|
  ansible.compatibility_mode = "2.0"
  ansible.playbook = "playbook.yml"  # - ansible.builtin.import_playbook: afmigoo.provision.claude_sandbox_from_scratch
  ansible.become = true
  ansible.extra_vars = {
    harden_enable: false,
  }
end
```

Vagrant's ansible provisioner needs a playbook path, so use a one-line local
playbook that imports the collection playbook.

## Development

```sh
pyenv virtualenv 3.14.6 afmigoo.provision     # once; see .python-version
make install    # pip packages and collections
make lint       # ansible-lint (production profile)
make build      # collection tarball
```

`make` lists every target.

CI (GitHub Actions) runs `make lint`, builds and installs the tarball to syntax-check the playbooks from it, and scans
for secrets (gitleaks) and workflow problems (actionlint, zizmor). The Molecule tests need VMs and stay local.

### Molecule tests

`extensions/molecule/` has one scenario per role (`agent_sandbox`, `claude_sandbox`,
`opencode_sandbox`, `vagrant`, `files`) or, for roles moved to that layout, `<role>-defaults`
with only the required vars and `<role>-full` with every part on (`base-defaults`, `base-full`,
`harden-defaults`, `harden-full`, `podman-defaults`, `podman-full`);
the playbooks only combine roles and are syntax-checked in CI. Each scenario runs its role alone with the role's test vars,
`roles/<role>/vars/test.yml` (`import_role` with `vars_from: test`; `test-full.yml` and
`test-<variant>.yml` in the others; the role never loads them itself). A scenario's `prepare.yml` sets up what the role expects
from the host, e.g. the users for `podman-defaults` or `agent_sandbox` for the agent roles.
Each boots five VMs (`vagrant` only the two Debian ones, `podman-full` all but Alpine) with vagrant-libvirt,
Debian 12 and 13 and Alpine 3.24 (1 vCPU, 1 GiB) and Ubuntu 24.04 and 26.04 (1 vCPU, 2 GiB), runs
prepare, converge, idempotence, then the role's `verification` entry point on all
of them at once, and destroys them.

```sh
make test-harden-defaults   # one scenario (molecule test -s harden-defaults)
make test                   # all of them, one VM at a time (molecule test --all)
make destroy                # clean up after an interrupted run
```

Scenarios run sequentially, so a test never uses more than one scenario's five
VMs (5 vCPU, 7 GiB) at a time. Don't pass `--workers` above 1 on a small host.

The harden and podman scenarios run converge in check mode on the fresh hosts first
(`check` before `converge`); the base ones can't (empty apt lists on the Debian
boxes until the role refreshes them). The base ones turn IPv6 off, so their hosts reboot;
base refreshes the apt cache and apk index itself, while the harden ones' `prepare.yml` does it
(in the playbooks base runs first); `podman-defaults`' `prepare.yml` refreshes the apt cache for the dry run, since
check mode doesn't run the role's own refresh, and creates the rootless users. The harden scenarios' verify adds
`harden-defaults/tasks/verify_checks.yml`: the running sysctls, modprobe, apt's
unattended-upgrades switch or run-parts' list of daily scripts, sshd's sftp subsystem and the login methods the
running sshd allows. `podman-full` sets `user.slice` resources and leaves out Alpine, which has no systemd.

`files` copies plain and vault-encrypted fixtures and checks their contents. The
vault password in `extensions/molecule/fixtures/` is a throwaway test secret,
allowlisted for gitleaks in `.gitleaks.toml`.

The agent scenarios clone a skill and a plugin marketplace from GitHub, so they
need network access.

Role conventions (variable prefixes, layout, check mode, tags, handlers) follow
`docs/ansible-roles/SKILL.md`. It is written as a skill, so it can be installed
for the agents with `agent_sandbox_skills` (`git:` this repository,
`path: docs/ansible-roles`).
