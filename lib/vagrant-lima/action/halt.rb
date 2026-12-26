# frozen_string_literal: true

module VagrantPlugins
  module Lima
    module Action
      # `limactl stop` shuts the guest down cleanly; with `vagrant halt -f`,
      # or for an instance in a broken state, it is just switched off.
      class Halt
        def initialize(app, _env)
          @app = app
        end

        def call(env)
          machine = env[:machine]
          force = env[:force_halt] || machine.state.id == :broken
          machine.ui.info(I18n.t("vagrant_lima.stopping"))
          machine.provider.driver.stop(machine.id, force: force)
          @app.call(env)
        end
      end
    end
  end
end
