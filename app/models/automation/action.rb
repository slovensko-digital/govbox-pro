# == Schema Information
#
# Table name: automation_actions
#
#  id                 :bigint           not null, primary key
#  action_object_type :string
#  type               :string
#  value              :string
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  action_object_id   :bigint
#  automation_rule_id :bigint           not null
#
module Automation
  class Action < ApplicationRecord
    belongs_to :automation_rule, class_name: 'Automation::Rule'
    belongs_to :action_object, polymorphic: true, optional: true

    validates :type, inclusion: { in: ->(_) { Automation::Action.subclasses.map(&:name) } }

    attr_accessor :delete_record

    ACTION_LIST = [
      'Automation::AddMessageThreadTagAction',
      'Automation::UnassignMessageThreadTagAction',
      'Automation::FireWebhookAction',
      'Automation::ChangeMessageThreadTitleAction',
      'Automation::AddFormObjectIdentifierToMessageThreadTitleAction',
      'Automation::AddSignatureRequestedFromAuthorMessageThreadTagAction',
      'Automation::AddMessageExportMetadataBoxNameAction'
    ].freeze

    def tag_list
      automation_rule.tenant.tags.pluck(:name, :id)
    end
  end

  # deprecated, fully replaced by AddMessageThreadTagAction
  class AddTagAction < Action
  end

  class UnassignMessageThreadTagAction < Action
    validates :action_object, presence: true
    validates :action_object_type, inclusion: { in: ["Tag"], message: "must be a tag" }, allow_nil: true
    validates_associated :action_object, message: "is not a valid tag"

    def run!(thing, _event)
      tag = action_object
      return if thing.tenant != tag.tenant

      object = if thing.respond_to? :thread
                 thing.thread
               else
                 thing
               end
      object.unassign_tag(tag) if tag && object.tags.include?(tag)
    end

    def object_based?
      true
    end
  end

  class AddMessageThreadTagAction < Action
    validates :action_object, presence: true
    validates :action_object_type, inclusion: { in: ["Tag"], message: "must be a tag" }, allow_nil: true
    validates_associated :action_object, message: "is not a valid tag"

    def run!(thing, _event)
      tag = action_object
      return if thing.tenant != tag.tenant

      object = if thing.respond_to? :thread
                 thing.thread
               else
                 thing
               end
      object.tags << tag if tag && object.tags.exclude?(tag)
    end

    def object_based?
      true
    end
  end

  class AddSignatureRequestedFromAuthorMessageThreadTagAction < Action
    def run!(message, _event)
      thread = message.thread
      tag = thread.tenant.tags.where(type: "SignatureRequestedFromTag", owner: message.author)

      thread.tags << tag if tag && thread.tags.exclude?(tag)
    end

    def object_based?
      false
    end
  end

  class ChangeMessageThreadTitleAction < Automation::Action
    validates :value, presence: true

    def run!(thing, _event)
      object = if thing.respond_to? :thread
                 thing.thread
               else
                 thing
               end
      new_value = value.gsub("{{title}}", object.title)
      object.title = new_value
      object.save!
    end

    def object_based?
      false
    end
  end

  class AddFormObjectIdentifierToMessageThreadTitleAction < Automation::Action
    def run!(message, _event)
      message_thread = message.thread
      match = message.form_object.name.match(/\A(\d+)[_\-]/)&.captures&.first

      if match
        message_thread.title = "#{match} - #{message_thread.title}"
        message_thread.save!
      end
    end

    def object_based?
      false
    end
  end

  class FireWebhookAction < Action
    validates :action_object, presence: true
    validates :action_object_type, inclusion: { in: ["Automation::Webhook"], message: "must be a webhook" }, allow_nil: true

    def run!(thing, event)
      webhook = action_object
      return unless thing.tenant == webhook.tenant

      FireWebhookJob.perform_later(webhook, thing, event, DateTime.now)
    end

    def object_based?
      true
    end
  end

  class AddMessageExportMetadataBoxNameAction < Automation::Action
    def run!(thing, _event)
      thing.export_metadata["box_name"] = value
      thing.save!
    end

    def object_based?
      false
    end
  end
end
