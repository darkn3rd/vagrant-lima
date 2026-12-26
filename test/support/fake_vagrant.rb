# frozen_string_literal: true

# The unit tests run on plain Ruby, without Vagrant. These stand-ins cover
# the little of Vagrant and log4r that the plugin, driver and errors use, and are
# only defined when the real ones aren't loaded.

unless defined?(Vagrant::Errors::VagrantError)
  module Vagrant
    module Errors
      class VagrantError < StandardError
        def self.error_namespace(namespace = nil)
          @namespace = namespace if namespace
          @namespace
        end

        def self.error_key(key = nil)
          @key = key if key
          @key
        end

        attr_reader :extra_data

        def initialize(extra_data = {})
          @extra_data = extra_data
          super("#{self.class.error_key}: #{extra_data.map { |k, v| "#{k}=#{v}" }.join(" ")}")
        end
      end
    end
  end
end

unless Vagrant.respond_to?(:plugin)
  module Vagrant
    # Records what a plugin registers, without loading what the blocks return
    class FakePlugin
      class << self
        def providers
          @providers ||= {}
        end

        def provider(name, **options)
          providers[name] = options
        end

        %i[name description config synced_folder].each { |dsl| define_method(dsl) { |*| nil } }
      end
    end

    def self.plugin(_version)
      FakePlugin
    end
  end
end

begin
  require "log4r"
rescue LoadError
  nil
end

unless defined?(Log4r::Logger)
  module Log4r
    class Logger
      def initialize(_name); end

      %i[debug info warn error].each { |level| define_method(level) { |*| nil } }
    end
  end
end
  # The driver does `require "log4r"`; the stand-in above satisfies it.
  $LOADED_FEATURES << "log4r.rb"

