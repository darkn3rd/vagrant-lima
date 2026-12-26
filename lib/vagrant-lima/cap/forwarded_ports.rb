# frozen_string_literal: true

require_relative "../forwarded_ports"

module VagrantPlugins
  module Lima
    module Cap
      module ForwardedPorts
        # { host port => guest port }, for `vagrant port`
        def self.forwarded_ports(machine)
          return if machine.state.id != :running

          Lima::ForwardedPorts.load(machine.data_dir).to_h { |port| [port[:host], port[:guest]] }
        end
      end
    end
  end
end
