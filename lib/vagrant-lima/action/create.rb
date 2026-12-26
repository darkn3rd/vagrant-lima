# frozen_string_literal: true

require_relative "../box_image"
require_relative "../instance_config"
require_relative "../instance_name"

module VagrantPlugins
  module Lima
    module Action
      # Creates the Lima instance from the box or template. What the machine
      # is based on is saved, for Configure to build on every time it starts.
      class Create
        DEFAULT_TEMPLATE = "template:default"
        BASE_FILE = "base.yaml"

        def initialize(app, _env)
          @app = app
        end

        def call(env)
          machine = env[:machine]
          base = Action.from_box?(machine) ? from_box(machine) : from_template(machine)
          machine.data_dir.join(BASE_FILE).write(InstanceConfig.dump(base))

          # Configure fills in the rest before the first start. The folders
          # are left out because Vagrant hasn't created missing ones yet.
          file = machine.data_dir.join("lima.yaml")
          file.write(InstanceConfig.dump(Configure.build(machine, base).merge("mounts" => [])))

          name = InstanceName.generate(env[:root_path].basename, machine.name)
          machine.provider.driver.create(name, file) { |level, text| Start.report(machine, level, text) }
          machine.id = name
          @app.call(env)
        end

        private

        def from_box(machine)
          box   = machine.box
          image = BoxImage.disk(box.directory, box.metadata)
          raise Errors::BoxDiskNotFound, box: box.name, path: box.directory.to_s if image.nil?

          machine.ui.info(I18n.t("vagrant_lima.creating_from_box", name: box.name, provider: box.provider))
          InstanceConfig.box_base(image, BoxImage.arch(box.metadata))
        end

        def from_template(machine)
          template = machine.provider_config.template || DEFAULT_TEMPLATE
          machine.ui.info(I18n.t("vagrant_lima.creating_from_template", template: template))
          machine.provider.driver.template(template)
        end
      end
    end
  end
end
