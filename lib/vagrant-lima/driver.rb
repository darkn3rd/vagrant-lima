# frozen_string_literal: true

require "json"
require "pathname"
require "yaml"

module VagrantPlugins
  module Lima
    # Runs limactl. Lima keeps all the state about its instances, so nothing
    # is cached here: every question is put to `limactl list`.
    class Driver
      # Older versions don't have everything the generated lima.yaml uses.
      MINIMUM_VERSION = "2.2.0"

      # What a limactl command printed: stdout, and the messages it logged as
      # [level, text] pairs.
      Result = Struct.new(:exit_code, :stdout, :messages) do
        def success?
          exit_code.zero?
        end

        # The text to show when the command failed: its errors and warnings,
        # or failing that everything it logged.
        def failure_text
          serious = messages.select { |level, _| %w[warning error fatal].include?(level) }
          (serious.empty? ? messages : serious).last(15).map(&:last).join("\n")
        end
      end

      def initialize(limactl = "limactl")
        @limactl = limactl
      end

      def check_version!
        out = run!("--version").stdout
        version = out[/\d+\.\d+\.\d+/]
        return if version.nil? || Gem::Version.new(version) >= Gem::Version.new(MINIMUM_VERSION)

        raise Errors::LimactlTooOld, version: version, minimum: MINIMUM_VERSION
      end

      # Every Lima instance, as `limactl list --json` describes them.
      def instances
        run!("list", "--json").stdout.each_line.filter_map do |line|
          JSON.parse(line) unless line.strip.empty?
        end
      end

      def instance(name)
        instances.find { |instance| instance["name"] == name }
      end

      # A template with everything it is based on merged in, as a Hash.
      def template(locator)
        yaml = run!("template", "copy", "--embed-all", locator, "-").stdout
        document = YAML.safe_load(yaml, aliases: true)
        return document if document.is_a?(Hash)

        raise Errors::TemplateInvalid, template: locator, message: "it is not a YAML mapping"
      rescue Psych::Exception => e
        raise Errors::TemplateInvalid, template: locator, message: e.message
      end

      def validate(file)
        run!("validate", file.to_s)
      end

      def create(name, file, &block)
        run!("create", "--name=#{name}", file.to_s, &block)
      end

      # Replaces a stopped instance's configuration. Written straight to its
      # lima.yaml, which Lima reads on start: `limactl edit --set` takes yq
      # expressions, where provisioning scripts would need escaping.
      def configure(name, file)
        validate(file)
        Pathname.new(instance(name)["dir"]).join("lima.yaml").write(File.read(file))
      end

      def start(name, timeout:, &block)
        result = run("start", "--timeout=#{timeout}s", name, &block)
        return if result.success?

        dir = instance(name)&.fetch("dir")
        raise Errors::StartFailed, name: name, output: result.failure_text, dir: dir
      end

      def stop(name, force: false)
        run!("stop", *("--force" if force), name)
      end

      def delete(name)
        run!("delete", "--force", name)
      end

      # The key Lima generates for all its instances, in LIMA_HOME/_config.
      def private_key_path(instance)
        File.expand_path("../_config/user", instance["dir"])
      end

      private

      def run!(*args, &block)
        result = run(*args, &block)
        return result if result.success?

        raise Errors::LimactlFailed, command: "limactl #{args.join(" ")}", output: result.failure_text
      end

      # Runs limactl, yielding each message it logs as (level, text).
      def run(*args)
        stdout = +""
        buffer = +""
        messages = []
        result = execute("--tty=false", "--log-format=json", *args) do |type, data|
          next stdout << data if type == :stdout

          buffer << data
          while (line = buffer.slice!(/\A.*\n/))
            next unless (message = parse_log(line))

            messages << message
            yield(*message) if block_given?
          end
        end
        last = parse_log(buffer)
        messages << last if last
        Result.new(result.exit_code, stdout, messages)
      end

      def execute(*args, &block)
        Vagrant::Util::Subprocess.execute(@limactl, *args, notify: %i[stdout stderr], &block)
      rescue Vagrant::Errors::CommandUnavailable
        raise Errors::LimactlNotFound, path: @limactl
      end

      # limactl's stderr is a JSON object per line, apart from what the
      # programs it runs print themselves.
      def parse_log(line)
        return if line.strip.empty?

        entry = JSON.parse(line)
        text = [entry["msg"], entry["error"]].compact.join(": ")
        [entry["level"], text]
      rescue JSON::ParserError, TypeError
        ["output", line.strip]
      end
    end
  end
end
