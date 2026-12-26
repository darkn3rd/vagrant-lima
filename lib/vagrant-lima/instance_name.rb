# frozen_string_literal: true

require "securerandom"

module VagrantPlugins
  module Lima
    # Names for Lima instances, such as "myproject-web-3fa9c1": readable in
    # `limactl list`, and unique, since Lima's names are global while
    # Vagrant's machine names are per project.
    module InstanceName
      # Lima puts unix sockets in a directory with the instance's name, and
      # macOS limits the path of a socket to 104 bytes.
      MAX_LENGTH = 40

      module_function

      def generate(project, machine, suffix = SecureRandom.hex(3))
        room = MAX_LENGTH - suffix.length - 1
        base = [project, machine].map { |part| clean(part) }.reject(&:empty?).join("-")
        # A long project name is cut before the machine's name is
        base = base[-room..] if base.length > room
        base = clean(base)
        base = "vagrant" if base.empty?
        "#{base}-#{suffix}"
      end

      # Only what is also valid in a hostname, as Lima makes one from it.
      def clean(text)
        text.to_s.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-+|-+\z/, "")
      end
    end
  end
end
