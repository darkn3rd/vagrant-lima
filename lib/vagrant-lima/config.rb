# frozen_string_literal: true

require_relative "forwarded_ports"

module VagrantPlugins
  module Lima
    class Config < Vagrant.plugin("2", :config)
      # Lima template to create the machine from, in place of a box:
      # "template:debian-13", a path or a URL.
      attr_accessor :template
      # Number of virtual CPUs. When nil, the template's own, or 2.
      attr_accessor :cpus
      # Memory in MiB. When nil, the template's own, or 2048.
      attr_accessor :memory
      # Disk size in GiB. When nil, the template's own, or Lima's default
      # (100). The disk is sparse, and it can grow but never shrink.
      attr_accessor :disk_size
      # "vz" or "qemu". When nil, Lima picks. Fixed once the machine exists.
      attr_accessor :vm_type
      # "virtiofs", "9p" or "reverse-sshfs". When nil, Lima picks.
      attr_accessor :mount_type
      # Name of the Lima network that carries private networks.
      attr_accessor :private_network
      # Any other lima.yaml settings, as a Hash merged over the plugin's.
      attr_accessor :settings
      # Path or name of the limactl binary.
      attr_accessor :limactl_path

      DEFAULTS = {
        template: nil, cpus: nil, memory: nil, disk_size: nil, vm_type: nil, mount_type: nil,
        private_network: "user-v2", settings: {}, limactl_path: "limactl"
      }.freeze

      def initialize
        DEFAULTS.each_key { |name| instance_variable_set("@#{name}", UNSET_VALUE) }
      end

      def finalize!
        DEFAULTS.each do |name, default|
          instance_variable_set("@#{name}", default) if instance_variable_get("@#{name}") == UNSET_VALUE
        end
      end

      def validate(machine)
        errors = _detected_errors

        errors << "lima.cpus must be a positive integer" unless @cpus.nil? || positive_int?(@cpus)
        unless @memory.nil? || (@memory.is_a?(Integer) && @memory >= 256)
          errors << "lima.memory must be an integer number of MiB, at least 256"
        end
        unless @disk_size.nil? || positive_int?(@disk_size)
          errors << "lima.disk_size must be a positive integer number of GiB"
        end
        errors << "lima.settings must be a Hash" unless @settings.is_a?(Hash)

        ForwardedPorts.duplicate_guests(ForwardedPorts.from_config(machine.config.vm.networks)).each do |port|
          errors << "guest port #{port} is forwarded more than once, but Lima forwards a guest port " \
                    "to one host port only"
        end

        { "lima provider" => errors }
      end

      private

      def positive_int?(value)
        value.is_a?(Integer) && value.positive?
      end
    end
  end
end
