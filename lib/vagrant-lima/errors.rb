# frozen_string_literal: true

module VagrantPlugins
  module Lima
    module Errors
      class LimaError < Vagrant::Errors::VagrantError
        error_namespace("vagrant_lima.errors")
      end

      # Each class's message is the locale entry of the same name in
      # snake_case, under vagrant_lima.errors.
      {
        LimactlNotFound:  :limactl_not_found,
        LimactlTooOld:    :limactl_too_old,
        LimactlFailed:    :limactl_failed,
        StartFailed:      :start_failed,
        BoxDiskNotFound:  :box_disk_not_found,
        TemplateInvalid:  :template_invalid,
        AddressInUse:     :address_in_use,
        AddressNotSet:    :address_not_set,
        FolderNotMounted: :folder_not_mounted
      }.each do |name, key|
        const_set(name, Class.new(LimaError) { error_key(key) })
      end
    end
  end
end
