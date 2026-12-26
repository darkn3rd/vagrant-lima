# frozen_string_literal: true

require_relative "test_helper"
require "open3"
require "vagrant-lima/private_network"

class PrivateNetworkTest < Minitest::Test
  Net = VagrantPlugins::Lima::PrivateNetwork

  def test_none
    assert_equal [false, [], []], Net.from_config([[:forwarded_port, { guest: 80 }]])
  end

  def test_fixed_addresses
    networks = [[:private_network, { ip: "192.168.56.10" }],
                [:private_network, { ip: "10.1.2.3", netmask: "255.255.0.0" }],
                [:private_network, { ip: "10.9.0.1", netmask: "16" }]]
    assert_equal [true, %w[192.168.56.10/24 10.1.2.3/16 10.9.0.1/16], []], Net.from_config(networks)
  end

  def test_dhcp_and_auto_config_false_have_no_address
    networks = [[:private_network, { type: "dhcp" }],
                [:private_network, { ip: "192.168.56.10", auto_config: false }]]
    assert_equal [true, [], []], Net.from_config(networks)
  end

  def test_unsupported
    networks = [[:public_network, {}], [:private_network, { ip: "fd00::1" }], [:private_network, { ip: "nonsense" }]]
    assert_equal ["public_network", "private_network fd00::1", "private_network nonsense"],
                 Net.from_config(networks).last
  end

  def test_script_is_valid_shell
    script = Net.script(%w[192.168.56.10/24 10.1.2.3/16])
    _, err, status = Open3.capture3("sh", "-n", stdin_data: script)
    assert status.success?, err
    assert script.start_with?("#!/bin/sh\n")
  end

  def instance(name, addresses, status = "Running")
    { "name" => name, "status" => status,
      "config" => { "provision" => [{ "mode" => "system", "script" => Net.script(addresses) }] } }
  end

  def test_conflicts
    others = [instance("me", ["192.168.56.10/24"]), instance("off", ["192.168.56.10/24"], "Stopped"),
              { "name" => "plain", "status" => "Running", "config" => {} },
              { "name" => "broken", "status" => "Running" }]
    assert_empty Net.conflicts(["192.168.56.10/24"], others, "me")

    others << instance("other", ["10.0.0.1/8", "192.168.56.10/16"])
    assert_equal({ "192.168.56.10" => "other" }, Net.conflicts(["192.168.56.10/24"], others, "me"))
  end
end
