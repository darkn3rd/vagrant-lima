# frozen_string_literal: true

require "pathname"
require "vagrant/action/builder"

module VagrantPlugins
  module Lima
    module Action
      include Vagrant::Action::Builtin

      action_root = Pathname.new(File.expand_path("action", __dir__))
      autoload :CheckLima, action_root.join("check_lima")
      autoload :ChoosePorts, action_root.join("choose_ports")
      autoload :Configure, action_root.join("configure")
      autoload :ConfigureNetworks, action_root.join("configure_networks")
      autoload :Create, action_root.join("create")
      autoload :Destroy, action_root.join("destroy")
      autoload :Halt, action_root.join("halt")
      autoload :Start, action_root.join("start")

      def self.builder
        Vagrant::Action::Builder.new
      end

      def self.message(key)
        I18n.t("vagrant_lima.#{key}")
      end

      # Whether the machine is made from its box. A Lima template wins, so a
      # Vagrantfile can name a box for other providers and a template for this
      # one.
      def self.from_box?(machine)
        machine.provider_config.template.nil? && !machine.config.vm.box.nil?
      end

      def self.action_up
        builder.tap do |b|
          b.use ConfigValidate
          b.use CheckLima
          b.use BoxCheckOutdated
          b.use Call, IsState, :not_created do |env, b2|
            if env[:result]
              b2.use HandleBox if from_box?(env[:machine])
              b2.use Create
            end
          end
          b.use action_start
        end
      end

      def self.action_start
        builder.tap do |b|
          b.use Call, IsState, :running do |env, b2|
            if env[:result]
              b2.use Message, message("already_running")
              next
            end

            # The first ones do their work after the machine has booted, in
            # reverse order: hostname, networks, folders, provisioners.
            # Setting the hostname can restart the guest's networking, so the
            # private addresses are checked after it.
            b2.use Provision
            b2.use SyncedFolderCleanup
            b2.use SyncedFolders
            b2.use ConfigureNetworks
            b2.use SetHostname
            b2.use ChoosePorts
            b2.use Configure
            b2.use Start
            b2.use WaitForCommunicator, [:running]
          end
        end
      end

      def self.action_halt
        builder.tap do |b|
          b.use ConfigValidate
          b.use Call, IsState, :not_created do |env, b2|
            if env[:result]
              b2.use Message, message("not_created")
              next
            end

            b2.use Call, IsState, :stopped do |env2, b3|
              if env2[:result]
                b3.use Message, message("already_stopped")
              else
                b3.use Halt
              end
            end
          end
        end
      end

      def self.action_reload
        builder.tap do |b|
          b.use ConfigValidate
          b.use Call, IsState, :not_created do |env, b2|
            if env[:result]
              b2.use Message, message("not_created")
              next
            end

            b2.use CheckLima
            b2.use action_halt
            b2.use action_start
          end
        end
      end

      def self.action_destroy
        builder.tap do |b|
          b.use Call, IsState, :not_created do |env, b2|
            if env[:result]
              b2.use Message, message("not_created")
              next
            end

            b2.use Call, DestroyConfirm do |env2, b3|
              if env2[:result]
                b3.use ConfigValidate
                b3.use ProvisionerCleanup, :before
                b3.use Destroy
                b3.use SyncedFolderCleanup
              else
                b3.use Message, message("will_not_destroy")
              end
            end
          end
        end
      end

      def self.action_provision
        running_only do |b|
          b.use Provision
        end
      end

      def self.action_ssh
        running_only do |b|
          b.use SSHExec
        end
      end

      def self.action_ssh_run
        running_only do |b|
          b.use SSHRun
        end
      end

      def self.running_only
        builder.tap do |b|
          b.use ConfigValidate
          b.use Call, IsState, :running do |env, b2|
            unless env[:result]
              b2.use Message, message("not_running")
              next
            end

            yield b2
          end
        end
      end
    end
  end
end
