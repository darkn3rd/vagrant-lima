# frozen_string_literal: true

require "pathname"

module VagrantPlugins
  module Lima
    # The disk image in a Vagrant box. Lima imports qcow2 and raw images
    # itself, so there is nothing to convert. Kept free of Vagrant so it can
    # be tested on its own.
    module BoxImage
      NAMES = %w[box_0.img box.img disk.img].freeze
      ARCHES = { "arm64" => "aarch64", "amd64" => "x86_64" }.freeze

      module_function

      # The box's boot disk: the first one its metadata.json lists, or else
      # the one with a conventional name. nil when there is none.
      def disk(box_dir, metadata)
        first = Array(metadata && metadata["disks"]).first
        listed = first.is_a?(Hash) ? first["path"] : first
        [*listed, *NAMES].map { |name| Pathname.new(box_dir).join(name) }.find(&:file?)
      end

      # Lima's name for the architecture the box declares, nil if it doesn't.
      def arch(metadata)
        declared = (metadata && metadata["architecture"]).to_s.strip.downcase
        ARCHES.fetch(declared, declared) unless declared.empty?
      end
    end
  end
end
