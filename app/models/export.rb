# == Schema Information
#
# Table name: exports
#
#  id                 :bigint           not null, primary key
#  failed_at          :datetime
#  finalized_at       :datetime
#  message_thread_ids :integer          default([]), not null, is an Array
#  parts              :jsonb            not null
#  settings           :jsonb            not null
#  skipped_pdf_paths  :string           default([]), not null, is an Array
#  started_at         :datetime
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  user_id            :bigint           not null
#
class Export < ApplicationRecord
  belongs_to :user
  before_save :set_default_template
  before_validation :normalize_settings
  validate :at_least_one_export_option, unless: :new_record?
  validate :at_least_one_message_format, unless: :new_record?
  validate :delivered_at_range_valid, unless: :new_record?

  DEFAULT_TEMPLATE = "{{ schranka.export_nazov }}/vlakno-{{ vlakno.id }}/sprava-{{ sprava.id }}/{{ subor.nazov }}"
  RETENTION = 30.days

  # An export runs once with the settings it was started with, other settings are a new export.
  # Returns false when the export was already started.
  def start
    with_lock do
      next false if started_at?

      update_columns(started_at: Time.current, updated_at: Time.current)
      user.notifications.create!(
        type: Notifications::ExportStarted,
        export: self
      )
      ExportJob.set(job_context: :medium).perform_later(self)
      true
    end
  end

  def message_threads
    MessageThread.where(id: message_thread_ids)
  end

  # Wrapper exposing settings to the form builder (see ExportSettings).
  def settings_object
    ExportSettings.new(settings)
  end

  # Persist a partial settings submission without dropping settings that the
  # form did not submit (e.g. per-form settings for forms not in the current
  # selection). Settings of a started export do not change.
  def update_settings(attributes)
    with_lock do
      if started_at?
        errors.add(:base, I18n.t('activerecord.errors.models.export.attributes.base.started'))
        next false
      end

      update(settings: settings_object.merge(attributes).to_h)
    end
  end

  def storage_path
    File.join(Rails.root, "storage", "exports", file_name)
  end

  def file_name
    old_name = "#{user.tenant.id}/govbox-pro-export-#{created_at.to_date}.zip" # Old naming logic
    new_name = "#{user.tenant.id}/govbox-pro-export-##{id}-#{created_at.to_date}.zip"
    File.exist?(File.join(Rails.root, "storage", "exports", old_name)) ? old_name : new_name
  end

  # The last day the file can be downloaded, DeleteExpiredExportsJob deletes it afterwards.
  # Older exports do not have the time they were finished recorded.
  def available_until
    (finalized_at || created_at).to_date + RETENTION
  end

  def expired?
    available_until.past?
  end

  def filtered_messages(message_thread)
    messages = case settings["message_direction"]
               when "outbox" then message_thread.messages.outbox
               when "inbox"  then message_thread.messages.inbox
               else               message_thread.messages
               end

    from = ActiveModel::Type::Date.new.cast(settings["delivered_at_from"])
    to   = ActiveModel::Type::Date.new.cast(settings["delivered_at_to"])
    messages = messages.where("delivered_at >= ?", from.beginning_of_day) if from
    messages = messages.where("delivered_at <= ?", to.end_of_day) if to
    messages
  end

  private

  def set_default_template
    self.settings ||= {}
    self.settings['templates'] ||= {}
    self.settings['templates']['default'] = DEFAULT_TEMPLATE if settings.dig('templates', 'default').blank?
  end

  def at_least_one_export_option
    errors.add(:base, I18n.t('activerecord.errors.models.export.attributes.base.empty_selection')) unless settings['summary'] || settings['messages']
  end

  def at_least_one_message_format
    if settings['messages'] && !settings_object.originals && !settings['pdf']
      errors.add(:base, I18n.t('activerecord.errors.models.export.attributes.base.empty_message_formats'))
    end
  end

  def normalize_settings
    self.settings ||= {}
    %w[summary messages originals pdf default].each do |flag|
      settings[flag] = ActiveModel::Type::Boolean.new.cast(settings[flag]) if settings.key?(flag)
    end
    %w[by_form by_type].each do |group|
      settings[group]&.transform_values! { |value| ActiveModel::Type::Boolean.new.cast(value) }
    end
    settings["message_direction"] = settings["message_direction"].presence&.then { |v|
      %w[all inbox outbox].include?(v) ? v : "all"
    } || "all"
    settings["delivered_at_from"] = ActiveModel::Type::Date.new.cast(settings["delivered_at_from"]) if settings.key?("delivered_at_from")
    settings["delivered_at_to"]   = ActiveModel::Type::Date.new.cast(settings["delivered_at_to"])   if settings.key?("delivered_at_to")
  end

  def delivered_at_range_valid
    from = settings["delivered_at_from"]
    to   = settings["delivered_at_to"]
    return unless from.is_a?(Date) && to.is_a?(Date)
    errors.add(:base, I18n.t('activerecord.errors.models.export.attributes.base.invalid_date_range')) if from > to
  end
end
