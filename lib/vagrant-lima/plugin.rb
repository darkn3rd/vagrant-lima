# frozen_string_literal: true

module VagrantPlugins
  module Lima
    class Plugin < Vagrant.plugin("2")
      name "lima"
      description "Provider that runs machines as Lima instances."

      config(:lima, :provider) do
        require_relative "config"
        Config
      end

      # A box is optional, since a Lima template can supply the image. The
      # box formats all hold a disk image Lima can import. The priority is
      # below the usual 5, so that installing the plugin doesn't change which
      # provider a plain `vagrant up` picks.
      provider(:lima, box_format: %w[raw libvirt vz], box_optional: true, parallel: true, priority: 4) do
        setup_i18n
        require_relative "provider"
        Provider
      end

      # Priority 8 makes it the default for lima machines, ahead of smb (7),
      # rsync (5) and nfs (5); it is not usable with other providers.
      synced_folder(:lima, 8) do
        setup_i18n
        require_relative "synced_folder"
        SyncedFolder
      end

      # For `vagrant port`
      provider_capability(:lima, :forwarded_ports) do
        require_relative "cap/forwarded_ports"
        Cap::ForwardedPorts
      end

      def self.setup_i18n
        return if @i18n_loaded

        I18n.load_path << File.expand_path("locales/en.yml", Lima.source_root)
        I18n.reload!
        @i18n_loaded = true
      end
    end
  end
end
