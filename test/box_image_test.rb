# frozen_string_literal: true

require_relative "test_helper"
require "fileutils"
require "tmpdir"
require "vagrant-lima/box_image"

class BoxImageTest < Minitest::Test
  BoxImage = VagrantPlugins::Lima::BoxImage

  def with_box(*files)
    Dir.mktmpdir do |dir|
      files.each { |file| FileUtils.touch(File.join(dir, file)) }
      yield dir
    end
  end

  def test_uses_the_first_disk_in_the_metadata
    with_box("root.img", "data.img", "box.img") do |dir|
      metadata = { "disks" => [{ "path" => "root.img" }, { "path" => "data.img" }] }
      assert_equal File.join(dir, "root.img"), BoxImage.disk(dir, metadata).to_s
    end
  end

  def test_falls_back_to_conventional_names
    with_box("box.img") { |dir| assert_equal "box.img", BoxImage.disk(dir, {}).basename.to_s }
    with_box("box_0.img") { |dir| assert_equal "box_0.img", BoxImage.disk(dir, nil).basename.to_s }
  end

  def test_no_disk
    with_box("box.ovf") { |dir| assert_nil BoxImage.disk(dir, {}) }
  end

  def test_architecture_names
    assert_equal "aarch64", BoxImage.arch("architecture" => "arm64")
    assert_equal "x86_64", BoxImage.arch("architecture" => "amd64")
    assert_equal "riscv64", BoxImage.arch("architecture" => "riscv64")
    assert_nil BoxImage.arch({})
    assert_nil BoxImage.arch(nil)
  end
end
