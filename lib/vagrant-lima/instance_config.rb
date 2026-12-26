# frozen_string_literal: true

require "yaml"

require_relative "forwarded_ports"
require_relative "private_network"

module VagrantPlugins
  module Lima
    # Builds an instance's lima.yaml: the base (a box's image or a Lima
    # template), what the Vagrantfile asks for, and `lima.settings` on top.
    # Kept free of Vagrant so it can be tested on its own.
    module InstanceConfig
      DEFAULT_CPUS = 2
      DEFAULT_MEMORY = 2048

      # Images with netplan (Ubuntu) can sit in systemd-networkd-wait-online
      # until it times out after two minutes, although the network is up,
      # because of how Lima renames the interface. Lima's own Ubuntu templates
      # set a parameter against it. That is enough for Ubuntu's images, but
      # not for one with a netplan file of its own, so for boxes this also
      # replaces the check, from the second boot on: the first isn't affected.
      NETPLAN_PARAM = { "internal_netplanOptional" => "true" }.freeze
      WAIT_ONLINE_SCRIPT = <<~'SH'
        #!/bin/sh
        # vagrant-lima: don't let the network check hold up the next boot
        bin=/usr/lib/systemd/systemd-networkd-wait-online
        dir=/etc/systemd/system/systemd-networkd-wait-online.service.d
        [ -d /etc/netplan ] && [ -x "$bin" ] || exit 0
        [ -e "$dir/zz-vagrant-lima.conf" ] && exit 0
        mkdir -p "$dir"
        printf '[Service]\nExecStart=\nExecStart=%s --any -o routable --timeout=30\n' "$bin" \
          >"$dir/zz-vagrant-lima.conf"
      SH

      # Boxes come with a vagrant user, by convention with this uid. Lima has
      # to be told, or it takes the user to have the host user's: with QEMU
      # its guest agent, which port forwarding needs, is then out of reach.
      BOX_UID = 1000

      module_function

      # Ubuntu's AppArmor profile only lets FUSE, which reverse-sshfs uses,
      # mount in a few places: home directories, /mnt, /media and /tmp. This
      # script allows the shared folders' own paths too. The rules for the
      # home directory are the ones Lima would put in this file itself.
      FUSE_OPTIONS = "fstype=@{fuse_types} options=(nosuid,nodev) " \
                     "options in (ro,rw,noatime,dirsync,nodiratime,noexec,sync)"

      def fuse_script(mounts)
        paths = ["@{HOME}", *mounts.map { |mount| %("#{mount["mountPoint"].chomp("/")}/") }]
        rules = paths.flat_map { |path| ["mount #{FUSE_OPTIONS} -> #{path},", "umount #{path},"] }
        <<~SH
          #!/bin/sh
          # vagrant-lima: let sshfs mount the shared folders
          [ -e /etc/apparmor.d/fusermount3 ] || exit 0
          mkdir -p /etc/apparmor.d/local
          cat >/etc/apparmor.d/local/fusermount3 <<'EOF'
          #{rules.join("\n")}
          EOF
          apparmor_parser -r /etc/apparmor.d/fusermount3
        SH
      end

      # How to share folders when neither the Vagrantfile nor Lima's own
      # default will do. 9p, Lima's default with QEMU, shows the host's uids
      # as they are, so a box's vagrant user couldn't write to the folders.
      def default_mount_type(vm_type, from_box:, host_uid: Process.uid)
        "reverse-sshfs" if from_box && vm_type.to_s == "qemu" && host_uid != BOX_UID
      end

      def box_base(image, arch)
        {
          "images"    => [{ "location" => image.to_s, "arch" => arch }.compact],
          "arch"      => arch,
          "user"      => { "uid" => BOX_UID },
          "param"     => NETPLAN_PARAM.dup,
          "provision" => [system_script(WAIT_ONLINE_SCRIPT)]
        }.compact
      end

      # options: cpus, memory (MiB), disk_size (GiB), vm_type, mount_type,
      # username, ssh_port, ports (ForwardedPorts), network (a Lima network's
      # name, or nil), addresses (PrivateNetwork), mounts, settings
      def build(base, options)
        config = base.dup
        config["cpus"]      = options[:cpus] || base["cpus"] || DEFAULT_CPUS
        config["memory"]    = mib(options[:memory]) || base["memory"] || mib(DEFAULT_MEMORY)
        config["disk"]      = "#{options[:disk_size]}GiB" if options[:disk_size]
        config["vmType"]    = options[:vm_type].to_s if options[:vm_type]
        config["mountType"] = options[:mount_type].to_s if options[:mount_type]
        config["user"]      = user(options[:username], base["user"])
        config["ssh"]       = (base["ssh"] || {}).merge("localPort" => options[:ssh_port] || 0)
        # Lima installs containerd in every instance unless told not to
        config["containerd"] = { "system" => false, "user" => false }.merge((base["containerd"] || {}).compact)
        # Only the Vagrantfile's synced folders: most templates share the
        # whole home directory
        config["mounts"]       = options[:mounts] || []
        config["portForwards"] = ForwardedPorts.rules(options[:ports] || [], base["portForwards"] || [])
        config["networks"]     = networks(options[:network], base["networks"])
        config["provision"]    = provision(options[:addresses], base["provision"])
        if config["mountType"] == "reverse-sshfs" && !config["mounts"].empty?
          # "boot" scripts run before Lima sets up FUSE
          config["provision"] += [{ "mode" => "boot", "script" => fuse_script(config["mounts"]) }]
        end
        deep_merge(config, stringify(options[:settings] || {}))
      end

      def dump(config)
        YAML.dump(config)
      end

      def user(name, base)
        { "name" => name, "home" => "/home/#{name}" }.merge((base || {}).compact)
      end

      def networks(name, base)
        base ||= []
        return base if name.nil? || base.any? { |network| network["lima"] == name }

        [{ "lima" => name, "interface" => PrivateNetwork::INTERFACE }] + base
      end

      def provision(addresses, base)
        ours = Array(addresses).empty? ? [] : [system_script(PrivateNetwork.script(addresses))]
        ours + (base || [])
      end

      def system_script(script)
        { "mode" => "system", "script" => script }
      end

      def mib(memory)
        "#{memory}MiB" if memory
      end

      # Hashes are merged; anything else, lists included, is replaced.
      def deep_merge(left, right)
        left.merge(right) do |_, old, new|
          old.is_a?(Hash) && new.is_a?(Hash) ? deep_merge(old, new) : new
        end
      end

      # Vagrantfiles use symbols freely; lima.yaml has only strings.
      def stringify(value)
        case value
        when Hash   then value.to_h { |key, item| [key.to_s, stringify(item)] }
        when Array  then value.map { |item| stringify(item) }
        when Symbol then value.to_s
        else value
        end
      end
    end
  end
end
