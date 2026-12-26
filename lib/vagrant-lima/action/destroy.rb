# frozen_string_literal: true

require_relative "../forwarded_ports"

module VagrantPlugins
  module Lima
    module Action
      class Destroy
        def initialize(app, _env)
          @app = app
        end

        def call(env)
          machine = env[:machine]
          machine.ui.info(I18n.t("vagrant_lima.destroying", name: machine.id))
          machine.provider.driver.delete(machine.id)
          ForwardedPorts.delete(machine.data_dir)
          machine.id = nil
          @app.call(env)
        end
      end
    end
  end
end
