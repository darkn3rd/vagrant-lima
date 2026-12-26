# frozen_string_literal: true

require "shellwords"

module VagrantPlugins
  module Lima
    # Shares host directories with Lima's own mounts: virtiofs with vz, 9p
    # with QEMU, or reverse-sshfs. Lima mounts them while the guest boots (see
    # Action::Configure), so this only checks that they are there.
    class SyncedFolder < Vagrant.plugin("2", :synced_folder)
      TYPE = :lima

      # The mounts for lima.yaml.
      def self.mounts(folders, root_path)
        folders.values.filter_map do |data|
          # Vagrant shares a folder without a guest path, but doesn't mount it.
          next unless data[:guestpath]

          {
            "location"   => File.expand_path(data[:hostpath], root_path),
            "mountPoint" => data[:guestpath],
            "writable"   => !Array(data[:mount_options]).include?("ro")
          }
        end
      end

      def usable?(machine, raise_error = false)
        return true if machine.provider_name == :lima
        raise Vagrant::Errors::SyncedFolderUnusable, type: TYPE.to_s if raise_error

        false
      end

      def prepare(machine, folders, _opts)
        ignored = folders.values.flat_map { |data| Array(data[:mount_options]) }.uniq - %w[ro rw]
        return if ignored.empty?

        machine.ui.warn(I18n.t("vagrant_lima.mount_options_ignored", options: ignored.join(", ")))
      end

      def enable(machine, folders, _opts)
        machine.ui.info(I18n.t("vagrant_lima.checking_folders"))
        folders.each_value do |data|
          next unless data[:guestpath]

          guestpath = data[:guestpath]
          machine.ui.detail("#{data[:hostpath]} => #{guestpath}")
          next if machine.communicate.test("mountpoint -q #{guestpath.shellescape}", sudo: true)

          raise Errors::FolderNotMounted, path: guestpath
        end
      end

      def cleanup(_machine, _opts); end
    end
  end
end
