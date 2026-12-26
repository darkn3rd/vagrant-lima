NAME := vagrant-lima
VERSION := $(shell sed -n 's/.*VERSION = "\(.*\)".*/\1/p' lib/vagrant-lima/version.rb)
GEM := pkg/$(NAME)-$(VERSION).gem
SOURCES := $(NAME).gemspec README.md LICENSE $(shell find lib locales -type f)

.PHONY: help test smoke build install uninstall clean

help:
	@echo "make test       run the unit tests"
	@echo "make smoke      boot real VMs with this checkout (BOX=... to pick the box)"
	@echo "make build      build $(GEM)"
	@echo "make install    build, then install it into Vagrant"
	@echo "make uninstall  remove the plugin from Vagrant"
	@echo "make clean      delete pkg/"

test:
	@ruby -Ilib -Itest -e 'Dir["test/*_test.rb"].each { |f| require_relative f }'

# Uses a throwaway VAGRANT_HOME, so the plugin needn't be installed
smoke: $(GEM)
	@scripts/smoke $(GEM)

build: $(GEM)

$(GEM): $(SOURCES)
	mkdir -p pkg
	gem build $(NAME).gemspec --output $@

install: $(GEM)
	vagrant plugin install $(GEM)

uninstall:
	vagrant plugin uninstall $(NAME)

clean:
	rm -rf pkg
