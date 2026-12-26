# frozen_string_literal: true

module VagrantPlugins
  module Lima
    module Action
      class CheckLima
        def initialize(app, _env)
          @app = app
        end

        def call(env)
          env[:machine].provider.driver.check_version!
          @app.call(env)
        end
      end
    end
  end
end
