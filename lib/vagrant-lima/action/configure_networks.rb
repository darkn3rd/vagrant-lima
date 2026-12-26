# frozen_string_literal: true

require_relative "../private_network"

module VagrantPlugins
  module Lima
    module Action
      # Makes sure the fixed private addresses are set once the machine is
      # up. A provisioning script in its lima.yaml sets them on every boot,
      # but anything that restarts the guest's networking after that, such as
      # changing its hostname, can drop them.
      class ConfigureNetworks
        def initialize(app, _env)
          @app = app
        end

        def call(env)
          @app.call(env)

          machine = env[:machine]
          _, addresses, = PrivateNetwork.from_config(machine.config.vm.networks)
          return if addresses.empty?

          machine.ui.info(I18n.t("vagrant_lima.configuring_networks"))
          addresses.each { |address| machine.ui.detail(address) }
          machine.communicate.sudo(PrivateNetwork.script(addresses),
                                   error_class: Errors::AddressNotSet, error_key: :address_not_set,
                                   addresses: addresses.join(", "))
        end
      end
    end
  end
end
