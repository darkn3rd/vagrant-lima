# frozen_string_literal: true

require_relative "test_helper"
require "open3"
require "tmpdir"
require "vagrant-lima/errors"
require "vagrant-lima/driver"

unless defined?(Vagrant::Util::Subprocess)
  module Vagrant
    module Errors
      class CommandUnavailable < VagrantError; end
    end

    module Util
      # Runs the command for real, with Vagrant's calling convention
      module Subprocess
        Result = Struct.new(:exit_code, :stdout, :stderr)

        def self.execute(*command, notify:)
          out, err, status = Open3.capture3(*command)
          # In pieces, since output doesn't arrive in whole lines
          err.each_char.each_slice(7) { |chars| yield :stderr, chars.join } if notify.include?(:stderr)
          yield :stdout, out
          Result.new(status.exitstatus, out, err)
        rescue Errno::ENOENT
          raise Errors::CommandUnavailable
        end
      end
    end
  end
end

class DriverTest < Minitest::Test
  Driver = VagrantPlugins::Lima::Driver
  Errors = VagrantPlugins::Lima::Errors
  FAKE = File.expand_path("fixtures/fake-limactl", __dir__)

  def with_lima(env = {})
    Dir.mktmpdir do |dir|
      vars = { "FAKE_LOG" => File.join(dir, "log"), "FAKE_DIR" => dir }.merge(env)
      saved = vars.keys.to_h { |key| [key, ENV.fetch(key, nil)] }
      vars.each { |key, value| ENV[key] = value }
      yield Driver.new(FAKE), dir
    ensure
      saved&.each { |key, value| ENV[key] = value }
    end
  end

  def test_instances
    with_lima do |driver, dir|
      assert_equal %w[one two], driver.instances.map { |instance| instance["name"] }
      assert_equal "Stopped", driver.instance("two")["status"]
      assert_nil driver.instance("three")
      assert_equal File.expand_path("../_config/user", dir), driver.private_key_path(driver.instance("one"))
    end
    with_lima("FAKE_DIR" => nil) { |driver, _| assert_empty driver.instances }
  end

  def test_version_check
    with_lima { |driver, _| assert_nil driver.check_version! }
    with_lima("FAKE_VERSION" => "1.2.0") do |driver, _|
      assert_raises(Errors::LimactlTooOld) { driver.check_version! }
    end
    with_lima("FAKE_VERSION" => "HEAD-abcdef") { |driver, _| assert_nil driver.check_version! }
  end

  def test_limactl_not_found
    assert_raises(Errors::LimactlNotFound) { Driver.new("/nonexistent/limactl").instances }
  end

  def test_template
    with_lima { |driver, _| assert_equal({ "cpus" => 4 }, driver.template("template:x")) }
    ["- a list", "a: [", ""].each do |yaml|
      with_lima("FAKE_TEMPLATE" => yaml) do |driver, _|
        assert_raises(Errors::TemplateInvalid) { driver.template("template:x") }
      end
    end
  end

  def test_configure_replaces_the_instances_yaml
    with_lima do |driver, dir|
      file = File.join(dir, "new.yaml")
      File.write(file, "cpus: 3\n")
      driver.configure("one", file)
      assert_equal "cpus: 3\n", File.read(File.join(dir, "lima.yaml"))
    end
  end

  def test_configure_leaves_the_yaml_alone_when_the_new_one_is_invalid
    with_lima("FAKE_INVALID" => "1") do |driver, dir|
      File.write(File.join(dir, "new.yaml"), "bad")
      File.write(File.join(dir, "lima.yaml"), "good")
      error = assert_raises(Errors::LimactlFailed) { driver.configure("one", File.join(dir, "new.yaml")) }
      assert_equal "field is wrong", error.extra_data[:output]
      assert_equal "good", File.read(File.join(dir, "lima.yaml"))
    end
  end

  def test_start_yields_messages_and_reports_failure
    with_lima do |driver, dir|
      seen = []
      error = assert_raises(Errors::StartFailed) do
        driver.start("one", timeout: 60) { |level, text| seen << [level, text] }
      end
      assert_equal [%w[info Starting], ["output", "not json"], ["fatal", "it broke"]], seen
      assert_equal "it broke", error.extra_data[:output]
      assert_equal dir, error.extra_data[:dir]
      assert_includes File.read(File.join(dir, "log")), "start --timeout=60s one"
    end
  end

  def test_stop
    with_lima do |driver, dir|
      driver.stop("one")
      driver.stop("one", force: true)
      log = File.read(File.join(dir, "log")).lines
      assert log[0].end_with?("stop one\n")
      assert log[1].end_with?("stop --force one\n")
    end
  end
end
