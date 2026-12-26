# frozen_string_literal: true

require_relative "lib/vagrant-lima/version"

Gem::Specification.new do |spec|
  spec.name          = "vagrant-lima"
  spec.version       = VagrantPlugins::Lima::VERSION
  spec.authors       = ["Joaquin Menchaca"]
  spec.license       = "MIT"
  spec.summary       = "Vagrant provider for Lima"
  spec.description   = "Runs Vagrant machines as Lima instances, from Vagrant boxes or Lima " \
                       "templates, with shared folders, private networks and forwarded ports."
  spec.homepage      = "https://github.com/darkn3rd/vagrant-lima"
  spec.required_ruby_version = ">= 3.0"

  spec.files = Dir["lib/**/*", "locales/**/*", "README.md", "LICENSE"]
  spec.require_paths = ["lib"]
end
