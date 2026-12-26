# frozen_string_literal: true

require "pathname"
require "vagrant/action/builtin/handle_forwarded_port_collisions"

require_relative "../forwarded_ports"

module VagrantPlugins
  module Lima
    module Action
      # Vagrant's own check for host ports that are taken, which moves ports
      # with `auto_correct: true` (SSH's always has it) to a free one in
      # config.vm.usable_port_range, and stops for any other. This adds:
      #
      # - One machine at a time. Vagrant guards the check with a lock that
      #   only works between processes, but machines started in parallel are
      #   threads of one process, and could pick the same port. Lima then
      #   waits for SSH until it times out.
      # - Host ports other machines forwarded last time they ran, in this
      #   project or any other in Vagrant's global machine index. vagrant-vz
      #   and vagrant-krunkit keep the same file, so theirs count too. A
      #   halted machine keeps its ports, as VirtualBox's do, so it can come
      #   back up on them.
      # - The ports this machine had last time, so that SSH's stays the same
      #   across halt and up, unless something else has taken it since.
      # - A check of whether a port is taken that is right on macOS 26 (see
      #   ForwardedPorts.in_use?).
      class ChoosePorts < Vagrant::Action::Builtin::HandleForwardedPortCollisions
        PROVIDERS = %w[lima krunkit vz].freeze
        LOCK = Mutex.new

        protected

        def handle(env)
          machine = env[:machine]
          networks = machine.config.vm.networks
          LOCK.synchronize do
            ForwardedPorts.restore_previous(networks, ForwardedPorts.load(machine.data_dir))
            env[:port_collision_extra_in_use] = ForwardedPorts.reserved(other_machines_ports(machine))
            env[:port_collision_port_check]   = ForwardedPorts.method(:in_use?)
            env[:port_collision_repair]       = true
            super
            # Saved before the next machine chooses, so that it sees them
            ForwardedPorts.save(machine.data_dir, ForwardedPorts.from_config(networks))
          end
        end

        private

        def other_machines_ports(machine)
          machine.env.machine_index.filter_map do |entry|
            next if entry.id == machine.index_uuid

            provider = entry.provider.to_s
            next unless PROVIDERS.include?(provider) && entry.local_data_path

            dir = Pathname.new(entry.local_data_path).join("machines", entry.name.to_s, provider)
            ForwardedPorts.load(dir)
          end
        end
      end
    end
  end
end
