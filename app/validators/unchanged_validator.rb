# frozen_string_literal: true

class UnchangedValidator < ActiveModel::EachValidator
  def validate_each(record, attribute, _value)
    return unless record.persisted? && record.attribute_changed?(attribute)

    record.errors.add(attribute, :immutable, **options.slice(:message))
  end
end
