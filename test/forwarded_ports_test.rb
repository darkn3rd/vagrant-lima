# frozen_string_literal: true

require_relative "test_helper"
require "tmpdir"
require "vagrant-lima/forwarded_ports"

class ForwardedPortsTest < Minitest::Test
  Ports = VagrantPlugins::Lima::ForwardedPorts
  SSH = [:forwarded_port, { id: "ssh", guest: 22, host: 2222, host_ip: "127.0.0.1", auto_correct: true }].freeze

  def web(**overrides)
    [:forwarded_port, { id: "web", guest: 80, host: 8080 }.merge(overrides)]
  end

  def test_opens_ports_on_localhost_by_default
    assert_equal %w[127.0.0.1 127.0.0.1 0.0.0.0],
                 Ports.from_config([web, web(host_ip: ""), web(host_ip: "0.0.0.0")]).map { |port| port[:host_ip] }
  end

  def test_skips_disabled_ports_and_other_networks
    assert_empty Ports.from_config([web(disabled: true), [:private_network, { ip: "192.168.56.10" }]])
  end

  def test_ssh_is_split_from_the_rest
    port, others = Ports.split_ssh(Ports.from_config([SSH, web]))
    assert_equal 2222, port
    assert_equal ["web"], others.map { |other| other[:id] }
    assert_nil Ports.split_ssh([]).first
  end

  def test_rules_match_any_guest_address_and_end_with_ignore
    rule, last = Ports.rules(Ports.from_config([web]))
    assert_equal({ "guestIP" => "0.0.0.0", "guestIPMustBeZero" => false, "guestPort" => 80,
                   "hostIP" => "127.0.0.1", "hostPort" => 8080, "proto" => "tcp" }, rule)
    assert last["ignore"]
    assert_equal [1, 65_535], last["guestPortRange"]
  end

  def test_rules_with_a_guest_ip_and_udp
    rule = Ports.rules(Ports.from_config([web(guest_ip: "192.168.56.10", protocol: "udp")])).first
    assert_equal ["192.168.56.10", "udp"], rule.values_at("guestIP", "proto")
    refute rule.key?("guestIPMustBeZero")
  end

  def test_template_rules_go_before_the_ignore_rule
    socket = { "guestSocket" => "/run/docker.sock", "hostSocket" => "docker.sock" }
    rules = Ports.rules([], [socket])
    assert_equal socket, rules.first
    assert rules.last["ignore"]
  end

  def test_duplicate_guests
    ports = [web, web(id: "again", host: 8081), web(id: "udp", host: 8082, protocol: "udp")]
    assert_equal ["80/tcp"], Ports.duplicate_guests(Ports.from_config(ports))
    assert_empty Ports.duplicate_guests(Ports.from_config([web, SSH]))
  end

  def test_reserved
    used = Ports.reserved([[{ host_ip: "127.0.0.1", host: 2222, protocol: "tcp" }],
                           [{ host_ip: "0.0.0.0", host: 80, protocol: "tcp" },
                            { host_ip: nil, host: 81, protocol: "tcp" },
                            { host_ip: nil, host: 53, protocol: "udp" }]])
    assert_equal Set["127.0.0.1"], used[2222]
    assert_includes used[80], "127.0.0.1"
    assert_includes used[81], "127.0.0.1"
    refute used.key?(53)
  end

  def test_restore_previous_only_moves_auto_correct_ports
    networks = [[:forwarded_port, SSH.last.dup], web]
    Ports.restore_previous(networks, [{ id: "ssh", host: 2201 }, { id: "web", host: 9999 }])
    assert_equal [2201, 8080], networks.map { |_, options| options[:host] }
  end

  def test_save_and_load
    Dir.mktmpdir do |dir|
      assert_empty Ports.load(dir)
      ports = Ports.from_config([web])
      Ports.save(dir, ports)
      assert_equal ports, Ports.load(dir)
      File.write(File.join(dir, Ports::FILE), "{")
      assert_empty Ports.load(dir)
      Ports.delete(dir)
      refute File.exist?(File.join(dir, Ports::FILE))
    end
  end

  def test_in_use
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    assert Ports.in_use?("127.0.0.1", port)
    assert Ports.in_use?(nil, port)
    server.close
    refute Ports.in_use?("127.0.0.1", port)
  end
end
