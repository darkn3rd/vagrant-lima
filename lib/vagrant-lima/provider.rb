# frozen_string_literal: true

require_relative "driver"

module VagrantPlugins
  module Lima
    class Provider < Vagrant.plugin("2", :provider)
      # The Vagrantfile isn't loaded yet when Vagrant asks this, so a
      # limactl that's only in `lima.limactl_path` counts as usable: the
      # driver raises a clear error later if it can't be run.
      def self.usable?(_raise_error = false)
        true
      end

      def self.installed?
        !Vagrant::Util::Which.which("limactl").nil?
      end

      def initialize(machine)
        @machine = machine
      end

      def action(name)
        method = "action_#{name}"
        Action.send(method) if Action.respond_to?(method)
      end

      def driver
        @driver ||= Driver.new(@machine.provider_config.limactl_path)
      end

      def ssh_info
        instance = driver.instance(@machine.id) if @machine.id
        return unless instance && instance["status"] == "Running"

        {
          host:             "127.0.0.1",
          port:             instance["sshLocalPort"],
          username:         instance.dig("config", "user", "name"),
          private_key_path: driver.private_key_path(instance)
        }
      end

      def state
        id    = state_id
        short = I18n.t("vagrant_lima.states.short_#{id}")
        long  = I18n.t("vagrant_lima.states.long_#{id}", name: @machine.id)
        Vagrant::MachineState.new(id, short, long)
      end

      def to_s
        "Lima (#{@machine.id || "new"})"
      end

      private

      def state_id
        return :not_created if @machine.id.nil?

        instance = driver.instance(@machine.id)
        if instance.nil?
          # Deleted behind Vagrant's back, with `limactl delete`
          @machine.id = nil
          return :not_created
        end

        case instance["status"]
        when "Running" then :running
        when "Stopped" then :stopped
        else :broken
        end
      end
    end
  end
end
