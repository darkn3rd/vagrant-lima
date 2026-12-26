# frozen_string_literal: true

require "yaml"

require_relative "../forwarded_ports"
require_relative "../instance_config"
require_relative "../private_network"
require_relative "../synced_folder"

module VagrantPlugins
  module Lima
    module Action
      # Brings the instance's lima.yaml in line with the Vagrantfile before
      # every start, so changes take effect with `vagrant reload`.
      class Configure
        extend Vagrant::Action::Builtin::MixinSyncedFolders

        def self.build(machine, base)
          config = machine.provider_config
          ssh_port, ports = ForwardedPorts.split_ssh(ForwardedPorts.from_config(machine.config.vm.networks))
          private_network, addresses, = PrivateNetwork.from_config(machine.config.vm.networks)
          mount_type = config.mount_type ||
                       InstanceConfig.default_mount_type(config.vm_type, from_box: Action.from_box?(machine))
          folders = synced_folders(machine)[SyncedFolder::TYPE] || {}

          InstanceConfig.build(
            base,
            cpus: config.cpus, memory: config.memory, disk_size: config.disk_size,
            vm_type: config.vm_type, mount_type: mount_type, settings: config.settings,
            username: machine.config.ssh.username || "vagrant",
            ssh_port: ssh_port, ports: ports, addresses: addresses,
            network: (config.private_network if private_network),
            mounts: SyncedFolder.mounts(folders, machine.env.root_path)
          )
        end

        def initialize(app, _env)
          @app = app
        end

        def call(env)
          machine = env[:machine]
          driver  = machine.provider.driver
          check_networks(machine, driver)

          base = YAML.safe_load(machine.data_dir.join(Create::BASE_FILE).read, aliases: true)
          file = machine.data_dir.join("lima.yaml")
          file.write(InstanceConfig.dump(self.class.build(machine, base)))
          driver.configure(machine.id, file)

          show(machine, ForwardedPorts.from_config(machine.config.vm.networks))
          @app.call(env)
        end

        private

        def check_networks(machine, driver)
          _, addresses, unsupported = PrivateNetwork.from_config(machine.config.vm.networks)
          unless unsupported.empty?
            machine.ui.warn(I18n.t("vagrant_lima.networks_ignored", networks: unsupported.join(", ")))
          end
          return if addresses.empty?

          ip, holder = PrivateNetwork.conflicts(addresses, driver.instances, machine.id).first
          raise Errors::AddressInUse, ip: ip, name: holder if ip
        end

        def show(machine, ports)
          return if ports.empty?

          machine.ui.info(I18n.t("vagrant_lima.forwarding_ports"))
          ports.each do |port|
            machine.ui.detail(I18n.t("vagrant_lima.forwarding_port",
                                     guest: port[:guest], protocol: port[:protocol],
                                     host: "#{port[:host_ip]}:#{port[:host]}"))
          end
        end
      end
    end
  end
end
