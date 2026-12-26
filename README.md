# vagrant-lima

A [Vagrant](https://www.vagrantup.com/) provider for
[Lima](https://lima-vm.io/). Each machine is a Lima instance, made from a
Vagrant box or from a Lima template, with:

- **shared folders**, through Lima's own mounts (virtiofs by default on macOS)
- **private networks** between machines, with fixed addresses
- **forwarded ports** on the host's localhost

Nothing needs root.

## Requirements

- Vagrant 2.4 or later
- Lima 2.2 or later: `brew install lima`

Tested with macOS 26.7.3 on Apple silicon, Vagrant 2.4.9, Lima 2.2.1 and QEMU
11.1.3, with the boxes `hako/ubuntu-26.04` and `hako/alpine-3.24` (libvirt) and
`hako/ubuntu-26.04-docker` (vz), and the template `template:ubuntu-26.04`. Intel
Macs and Linux hosts haven't been tried.

## Install

From a checkout:

```bash
make install
```

## Usage

```ruby
Vagrant.configure("2") do |config|
  config.vm.box = "hako/ubuntu-26.04"

  config.vm.define "web" do |web|
    web.vm.network "private_network", ip: "192.168.56.10"
    web.vm.network "forwarded_port", guest: 80, host: 8080
  end

  config.vm.define "db" do |db|
    db.vm.network "private_network", ip: "192.168.56.11"
  end
end
```

```bash
vagrant up --provider lima
```

Name the provider, or set `VAGRANT_DEFAULT_PROVIDER=lima`: the plugin has a
lower priority than other providers, so installing it doesn't change what a
plain `vagrant up` uses.

Machines start in parallel. If one has to be up before the next, use
`vagrant up --no-parallel`.

Supported commands: `up`, `halt`, `reload`, `destroy`, `ssh`, `ssh-config`,
`provision`, `port`, `status`. Changes to the Vagrantfile take effect with
`vagrant reload`. [example_vagrantfile/Vagrantfile](example_vagrantfile/Vagrantfile)
is a complete two-machine example.

## Boxes and templates

A machine's image comes from one of:

- **A box** in `raw`, `libvirt` or `vz` format. It must have cloud-init and let
  it run when there is a seed, since that is how Lima sets up a guest. Many
  Vagrant boxes don't have cloud-init; such a machine boots, but `vagrant up`
  times out. Raise `config.vm.boot_timeout` if a machine is only slow.
- **A Lima template**: `lima.template = "template:debian-13"`, a path or a URL.
  It takes precedence over `config.vm.box`, so one Vagrantfile can have a box for
  other providers and a template for this one. With neither, the machine is made
  from `template:default`. The template's provisioning, socket forwards and so on
  are kept; its mounts are not, as they usually share your whole home directory.

```ruby
config.vm.provider :lima do |lima|
  lima.template = "template:docker"
end
```

## Configuration

| Option | Default | Description |
| --- | --- | --- |
| `template` | `nil` | Lima template to use in place of a box |
| `cpus` | the template's, or `2` | Virtual CPUs |
| `memory` | the template's, or `2048` | Memory in MiB |
| `disk_size` | the template's, or 100 | Disk size in GiB. It takes up only what is used, and can grow but not shrink |
| `vm_type` | Lima's choice | `"vz"` or `"qemu"`; can't change once the machine exists |
| `mount_type` | Lima's choice | `"virtiofs"`, `"9p"` or `"reverse-sshfs"` |
| `private_network` | `"user-v2"` | Lima network that carries private networks |
| `settings` | `{}` | Any other [lima.yaml](https://lima-vm.io/docs/config/) settings |
| `limactl_path` | `"limactl"` | limactl binary |

`settings` is merged over what the plugin generates. Hashes are merged, lists
replaced. For example, Rosetta:

```ruby
lima.settings = { vmOpts: { vz: { rosetta: { enabled: true, binfmt: true } } } }
```

The user in the guest is `vagrant`, or `config.ssh.username` if set, with the SSH
key Lima generates. containerd, which Lima otherwise installs in every instance,
is left out unless a template or `settings` asks for it.

## Shared folders

Synced folders, `/vagrant` included, use Lima's mounts unless they have another
`type`. They are writable; `mount_options: ["ro"]` makes one read-only.

With vz, files belong to whichever guest user looks at them, so ownership isn't
a concern. With QEMU, a machine made from a box uses `reverse-sshfs`, because
over 9p the box's user couldn't write to your files; Lima installs sshfs in the
guest for it on the first boot, which needs internet access.

## Private networks

```ruby
config.vm.network "private_network", ip: "192.168.56.10"
config.vm.network "private_network", type: "dhcp"
```

Machines are plugged into Lima's `user-v2` network, a virtual switch Lima runs
as an ordinary program. Each gets an address from its DHCP server
(`192.168.104.0/24`), and fixed addresses are added to the same interface.
Machines can also reach each other as `lima-NAME.internal`, where NAME is the
instance's name in `limactl list`.

- **The host can't reach private addresses**, unlike with VirtualBox. Use
  forwarded ports.
- All Lima instances on `user-v2` share it, whichever project they're from, so
  every machine needs its own address. `vagrant up` stops if a running
  vagrant-lima machine already has it.
- `public_network` and IPv6 addresses are ignored, with a warning.

`lima.private_network` can name another network from
`~/.lima/_config/networks.yaml`, such as `shared`, which the host can reach but
which needs [socket_vmnet](https://lima-vm.io/docs/config/network/vmnet/)
installed as root. This hasn't been tested.

## Forwarded ports

```ruby
config.vm.network "forwarded_port", guest: 80, host: 8080
config.vm.network "forwarded_port", guest: 53, host: 5353, protocol: "udp"
config.vm.network "forwarded_port", guest: 443, host: 8443, host_ip: "0.0.0.0"
```

- Ports are opened on `127.0.0.1` only. Other providers open them on every
  interface; `host_ip: "0.0.0.0"` does that here.
- The guest's service can listen on any of its addresses, `127.0.0.1` included.
- Lima opens the host's port when the service starts listening, about a second
  later, so nothing listens on the host before that.
- A guest port can be forwarded to only one host port.
- Only the ports in the Vagrantfile are forwarded. Lima's own default, forwarding
  every port the guest opens, is turned off.

A host port that's taken stops `vagrant up`, unless it has `auto_correct: true`
(SSH's always does). A machine keeps its ports while it's halted.

## How it works

`vagrant up` writes a `lima.yaml` from the Vagrantfile (a copy is in
`.vagrant/machines/NAME/lima/`), and runs `limactl create` and `limactl start`.
The instance is an ordinary one, so `limactl shell`, `limactl list` and so on
work with it, but its `lima.yaml` is rewritten each time Vagrant starts it.

In boxes with netplan, the plugin also adds a systemd drop-in,
`systemd-networkd-wait-online.service.d/zz-vagrant-lima.conf`. Without it, some
boots wait two minutes for a network that is already up.

## Development

```bash
make test     # unit tests, on plain Ruby
make smoke    # boots three real VMs with this checkout, in about 80 seconds
```
