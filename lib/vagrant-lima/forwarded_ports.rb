# frozen_string_literal: true

require "fileutils"
require "json"
require "pathname"
require "set"
require "socket"

module VagrantPlugins
  module Lima
    # Forwarded ports (`config.vm.network "forwarded_port"`). Kept free of
    # Vagrant so it can be tested on its own.
    #
    # A port is a Hash with :id, :host_ip, :host, :guest_ip, :guest and
    # :protocol. Without a host_ip in the Vagrantfile a port is only opened on
    # the host's localhost, as Lima does by default.
    module ForwardedPorts
      FILE = "forwarded_ports.json"
      LOCALHOST = "127.0.0.1"
      EVERY_ADDRESS = "0.0.0.0"
      SSH_ID = "ssh"

      module_function

      # The enabled forwarded ports from config.vm.networks. Vagrant always
      # defines one with id "ssh" (guest 22, host 2222).
      def from_config(networks)
        networks.filter_map do |type, options|
          next unless type == :forwarded_port
          next if options[:disabled]

          {
            id:       options[:id].to_s,
            host_ip:  presence(options[:host_ip]) || LOCALHOST,
            host:     options[:host].to_i,
            guest_ip: presence(options[:guest_ip]),
            guest:    options[:guest].to_i,
            protocol: (options[:protocol] || "tcp").to_s
          }
        end
      end

      # The host port for SSH, and the other ports. Lima always forwards SSH
      # itself, and only needs to be told the host port.
      def split_ssh(ports)
        ssh, others = ports.partition { |port| port[:id] == SSH_ID }
        [ssh.first && ssh.first[:host], others]
      end

      # Guest ports forwarded to more than one host port, as "8000/tcp".
      # Lima goes by the first rule that matches a guest port, so the second
      # would silently do nothing.
      def duplicate_guests(ports)
        _, others = split_ssh(ports)
        others.group_by { |port| port.values_at(:guest_ip, :guest, :protocol) }
              .select { |_, same| same.size > 1 }
              .map { |(_, guest, protocol), _| "#{guest}/#{protocol}" }
      end

      # The portForwards rules for lima.yaml. A guest service is matched
      # whichever address it listens on, unless guest_ip names one. The last
      # rule turns off Lima's default of forwarding every port the guest
      # opens; `extra` rules, from a template, go before it.
      def rules(ports, extra = [])
        rules = ports.map do |port|
          rule = {
            "guestIP"   => port[:guest_ip] || EVERY_ADDRESS,
            "guestPort" => port[:guest],
            "hostIP"    => port[:host_ip],
            "hostPort"  => port[:host],
            "proto"     => port[:protocol]
          }
          rule["guestIPMustBeZero"] = false unless port[:guest_ip]
          rule
        end
        rules + extra + [{
          "guestIP"           => EVERY_ADDRESS,
          "guestIPMustBeZero" => false,
          "guestPortRange"    => [1, 65_535],
          "proto"             => "any",
          "ignore"            => true
        }]
      end

      # The ports a machine forwarded last time it ran, from its data dir.
      def load(dir)
        path = Pathname.new(dir).join(FILE)
        return [] unless path.file?

        JSON.parse(path.read, symbolize_names: true)
      rescue JSON::ParserError
        []
      end

      def save(dir, ports)
        Pathname.new(dir).join(FILE).write(JSON.pretty_generate(ports))
      end

      def delete(dir)
        FileUtils.rm_f(Pathname.new(dir).join(FILE))
      end

      # Host ports other machines hold, as HandleForwardedPortCollisions
      # wants them: { port => Set of host IPs }. It compares addresses
      # literally, so a port held on every address is also listed under
      # localhost.
      def reserved(port_lists)
        port_lists.flatten.each_with_object({}) do |port, used|
          next unless port[:protocol].to_s == "tcp"

          ip = port[:host_ip] || EVERY_ADDRESS
          ips = (used[port[:host].to_i] ||= Set.new) << ip
          ips << LOCALHOST << "*" if ip == EVERY_ADDRESS
        end
      end

      # Puts back the host ports this machine used last time, matched by id,
      # into config.vm.networks, so a machine keeps its ports across halt and
      # up. Only for ports with auto_correct, whose host port Vagrant may
      # have moved; a port without it keeps the host port the Vagrantfile
      # gives. Changes the options in place, as HandleForwardedPortCollisions
      # does when it moves a port.
      def restore_previous(networks, previous)
        by_id = previous.to_h { |port| [port[:id].to_s, port[:host].to_i] }
        networks.each do |type, options|
          next unless type == :forwarded_port && options[:auto_correct]

          old = by_id[options[:id].to_s]
          options[:host] = old if old && old.positive?
        end
      end

      CONNECT_TIMEOUT = 0.5

      # Whether something on the host accepts connections on host_ip:port,
      # for Vagrant's HandleForwardedPortCollisions to use in place of its
      # own check.
      #
      # Vagrant's check calls Socket.tcp with connect_timeout, which in the
      # Ruby 3.3 bundled with Vagrant 2.4.9 reports a refused connection as
      # a successful one on macOS 26, so every port looks taken. A plain
      # connect with a timeout gets it right.
      def in_use?(host_ip, port)
        TCPSocket.new(presence(host_ip) || LOCALHOST, port, connect_timeout: CONNECT_TIMEOUT).close
        true
      rescue SystemCallError, IO::TimeoutError
        false
      end

      def presence(value)
        value.to_s.empty? ? nil : value.to_s
      end
    end
  end
end
