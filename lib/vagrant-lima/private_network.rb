# frozen_string_literal: true

require "ipaddr"

module VagrantPlugins
  module Lima
    # Private networks (`config.vm.network "private_network"`). They all go
    # over one Lima network, normally "user-v2": a virtual switch that Lima
    # runs as an ordinary program, which every instance on it is plugged
    # into. Lima's DHCP server gives each machine an address there; a fixed
    # `ip:` is added to the same interface. Kept free of Vagrant so it can be
    # tested on its own.
    module PrivateNetwork
      # Marks the generated provisioning script, so a machine's addresses can
      # be found in its Lima configuration.
      MARKER = "# vagrant-lima private_network:"
      INTERFACE = "lima0"

      module_function

      # Returns whether there is any private network, their fixed addresses
      # ("192.168.56.10/24"), and descriptions of the networks that aren't
      # supported.
      def from_config(networks)
        wanted = false
        addresses = []
        unsupported = []
        networks.each do |type, options|
          case type
          when :private_network
            wanted = true
            next if options[:ip].nil? || options[:auto_config] == false

            address = cidr(options[:ip], options[:netmask])
            address ? addresses << address : unsupported << "private_network #{options[:ip]}"
          when :public_network
            unsupported << "public_network"
          end
        end
        [wanted, addresses.uniq, unsupported]
      end

      # "192.168.56.10", "255.255.255.0" => "192.168.56.10/24", or nil if it
      # isn't an IPv4 address and netmask.
      def cidr(ip, netmask)
        return unless IPAddr.new(ip.to_s).ipv4?

        mask = netmask.to_s.empty? ? "24" : netmask.to_s
        "#{ip}/#{IPAddr.new("0.0.0.0/#{mask}").prefix}"
      rescue IPAddr::Error
        nil
      end

      # A script that adds the addresses. user-v2 replaces the guest's usual
      # network, so its interface is the one with the default route; Lima
      # gives any other network an interface of its own.
      def script(addresses)
        <<~SH
          #!/bin/sh
          #{MARKER} #{addresses.join(" ")}
          set -e
          dev=#{INTERFACE}
          [ -e "/sys/class/net/$dev" ] ||
            dev=$(ip -4 route show default | sed -n 's/.* dev \\([^ ]*\\).*/\\1/p' | head -n 1)
          for address in #{addresses.join(" ")}; do
            ip address replace "$address" dev "$dev"
          done
        SH
      end

      # Which of the addresses another running instance has:
      # { "192.168.56.10" => "instance name" }. All projects share the
      # network, so two of them can ask for the same address.
      def conflicts(addresses, instances, own_name)
        wanted = addresses.map { |address| address.split("/").first }
        instances.each_with_object({}) do |instance, found|
          next if instance["name"] == own_name || instance["status"] != "Running"

          (wanted & held_by(instance)).each { |ip| found[ip] = instance["name"] }
        end
      end

      def held_by(instance)
        Array(instance.dig("config", "provision")).flat_map do |provision|
          line = provision["script"].to_s.lines.find { |text| text.start_with?(MARKER) }
          line.to_s.delete_prefix(MARKER).split.map { |address| address.split("/").first }
        end
      end
    end
  end
end
