# frozen_string_literal: true

require_relative "test_helper"
require "open3"
require "vagrant-lima/instance_config"

class InstanceConfigTest < Minitest::Test
  Config = VagrantPlugins::Lima::InstanceConfig

  def build(base = {}, **options)
    Config.build(base, { username: "vagrant" }.merge(options))
  end

  def test_box_base
    base = Config.box_base("/boxes/box_0.img", "aarch64")
    assert_equal [{ "location" => "/boxes/box_0.img", "arch" => "aarch64" }], base["images"]
    assert_equal "aarch64", base["arch"]
    refute Config.box_base("/boxes/box_0.img", nil).key?("arch")
  end

  def test_a_boxs_user_has_the_conventional_uid
    config = build(Config.box_base("/x", nil))
    assert_equal({ "name" => "vagrant", "home" => "/home/vagrant", "uid" => 1000 }, config["user"])
  end

  def test_default_mount_type
    assert_equal "reverse-sshfs", Config.default_mount_type(:qemu, from_box: true, host_uid: 501)
    assert_nil Config.default_mount_type("qemu", from_box: true, host_uid: 1000)
    assert_nil Config.default_mount_type("qemu", from_box: false, host_uid: 501)
    assert_nil Config.default_mount_type(nil, from_box: true, host_uid: 501)
  end

  def test_reverse_sshfs_gets_an_apparmor_rule_for_each_folder
    mounts = [{ "location" => "/src", "mountPoint" => "/vagrant", "writable" => true }]
    boot = ->(config) { config["provision"].find { |script| script["mode"] == "boot" } }
    script = boot.call(build(mounts: mounts, mount_type: "reverse-sshfs"))["script"]
    _, err, status = Open3.capture3("sh", "-n", stdin_data: script)
    assert status.success?, err
    assert_includes script, %(\numount "/vagrant/",\n)
    assert_includes script, "\nEOF\n"
    assert_nil boot.call(build(mounts: mounts))
    assert_nil boot.call(build(mount_type: "reverse-sshfs"))
  end

  def test_wait_online_script_is_valid_shell
    _, err, status = Open3.capture3("sh", "-n", stdin_data: Config::WAIT_ONLINE_SCRIPT)
    assert status.success?, err
    assert_includes Config::WAIT_ONLINE_SCRIPT, '\nExecStart=\n'
  end

  def test_defaults
    config = build
    assert_equal [2, "2048MiB"], config.values_at("cpus", "memory")
    assert_equal({ "name" => "vagrant", "home" => "/home/vagrant" }, config["user"])
    assert_equal({ "system" => false, "user" => false }, config["containerd"])
    assert_equal({ "localPort" => 0 }, config["ssh"])
    assert_empty config["mounts"]
    assert_empty config["networks"]
    %w[disk vmType mountType].each { |key| refute config.key?(key), key }
  end

  def test_vagrantfile_wins_over_template_wins_over_defaults
    template = { "cpus" => 4, "memory" => "8GiB", "containerd" => { "system" => true, "user" => nil } }
    config = build(template, memory: 1024)
    assert_equal [4, "1024MiB"], config.values_at("cpus", "memory")
    assert_equal({ "system" => true, "user" => false }, config["containerd"])
  end

  def test_only_the_vagrantfiles_folders_are_mounted
    mounts = [{ "location" => "/src", "mountPoint" => "/vagrant", "writable" => true }]
    assert_equal mounts, build({ "mounts" => [{ "location" => "~" }] }, mounts: mounts)["mounts"]
  end

  def test_private_network_goes_before_the_templates_own
    template = { "networks" => [{ "vzNAT" => true }], "provision" => [{ "mode" => "user", "script" => "x" }] }
    config = build(template, network: "user-v2", addresses: ["192.168.56.10/24"])
    assert_equal ["user-v2", nil], config["networks"].map { |network| network["lima"] }
    assert_includes config["provision"].first["script"], "192.168.56.10/24"
    assert_equal "x", config["provision"].last["script"]
  end

  def test_network_already_in_the_template_is_not_added_twice
    assert_equal 1, build({ "networks" => [{ "lima" => "user-v2" }] }, network: "user-v2")["networks"].size
  end

  def test_settings_are_merged_last
    config = build({}, cpus: 2, settings: { cpus: 6, vmOpts: { vz: { rosetta: { enabled: true } } },
                                            ssh: { forwardAgent: true }, vmType: :vz }, ssh_port: 2222)
    assert_equal 6, config["cpus"]
    assert_equal true, config.dig("vmOpts", "vz", "rosetta", "enabled")
    assert_equal({ "localPort" => 2222, "forwardAgent" => true }, config["ssh"])
    assert_equal "vz", config["vmType"]
  end

  def test_the_base_is_not_changed
    base = Config.box_base("/x", nil)
    before = Marshal.load(Marshal.dump(base))
    build(base, settings: { param: { a: "b" } }, network: "user-v2", addresses: ["10.0.0.1/8"])
    assert_equal before, base
  end
end
