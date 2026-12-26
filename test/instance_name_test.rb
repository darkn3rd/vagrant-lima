# frozen_string_literal: true

require_relative "test_helper"
require "vagrant-lima/instance_name"

class InstanceNameTest < Minitest::Test
  InstanceName = VagrantPlugins::Lima::InstanceName

  def test_project_machine_and_suffix
    assert_equal "my-project-web-abc123", InstanceName.generate("My_Project", :web, "abc123")
  end

  def test_unique
    refute_equal InstanceName.generate("a", "b"), InstanceName.generate("a", "b")
  end

  def test_long_names_keep_the_machine_name_and_fit
    name = InstanceName.generate("p" * 80, "web", "abc123")
    assert_operator name.length, :<=, InstanceName::MAX_LENGTH
    assert name.end_with?("p-web-abc123")
  end

  def test_nothing_usable_in_the_names
    assert_equal "vagrant-abc123", InstanceName.generate("日本", "...", "abc123")
  end
end
