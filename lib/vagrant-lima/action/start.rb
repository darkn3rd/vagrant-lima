# frozen_string_literal: true

module VagrantPlugins
  module Lima
    module Action
      class Start
        # Shows what limactl logs, without the host agent's running
        # commentary, or messages about what Vagrant does itself.
        def self.report(machine, level, text)
          case level
          when "warning", "error", "fatal"
            machine.ui.warn(text)
          when "info"
            return if text.start_with?("[hostagent]", "READY", "SSH Local Port", "Using the existing",
                                       "Run `limactl", "Terminal is not available")

            machine.ui.detail(text)
          end
        end

        def initialize(app, _env)
          @app = app
        end

        def call(env)
          machine = env[:machine]
          machine.ui.info(I18n.t("vagrant_lima.starting", name: machine.id))
          machine.provider.driver.start(machine.id, timeout: machine.config.vm.boot_timeout) do |level, text|
            self.class.report(machine, level, text)
          end
          @app.call(env)
        end
      end
    end
  end
end
