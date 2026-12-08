# == Schema Information
#
# Table name: messages
#
#  id                 :bigint           not null, primary key
#  collapsed          :boolean          default(FALSE), not null
#  delivered_at       :datetime         not null
#  export_metadata    :jsonb            not null
#  html_visualization :text
#  metadata           :json
#  outbox             :boolean          default(FALSE), not null
#  read               :boolean          default(FALSE), not null
#  recipient_name     :string
#  replyable          :boolean          default(TRUE), not null
#  sender_name        :string
#  title              :string
#  type               :string
#  uuid               :uuid             not null
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  author_id          :bigint
#  import_id          :bigint
#  message_thread_id  :bigint           not null
#
class Upvs::MessageDraft < MessageDraft
  # UPVS processes SKTalk messages up to 50 MB (51200 kB), see the UPVS G2G integration manual
  MAX_MESSAGE_SIZE = 50.megabytes

  def self.policy_class
    MessageDraftPolicy
  end

  def self.load_from_params(message_params, tenant: nil, box:)
    raise InvalidSenderError unless box

    message_params = message_params.permit(
      :type,
      :uuid,
      :title,
      metadata: [
        :correlation_id,
        :reference_id,
        :business_id,
        :sender_uri,
        :recipient_uri,
        :sender_business_reference,
        :recipient_business_reference,
        :posp_id,
        :posp_version,
        :message_type,
        :sktalk_class
      ]
    )

    message = ::Message.build(message_params.except(:objects, :tags).merge(
        {
          sender_name: box.name,
          outbox: true,
          replyable: false,
          delivered_at: Time.now
        }
      )
    )
    message.recipient_name = Upvs::ServiceWithFormAllowRule.matching_metadata(message.metadata).where(institution_uri: message.metadata['recipient_uri'])&.take&.institution_name


    message.thread = box.message_threads&.find_or_build_by_merge_uuid(
      box: box,
      merge_uuid: message.metadata['correlation_id'],
      title: message.title,
      delivered_at: message.delivered_at
    )

    message
  end

  def submit
    Govbox::SubmitMessageDraftAction.run(self)
  end

  def submittable?
    super && !too_large?
  end

  def not_submittable_errors
    super.tap do |errors|
      errors << "Správa je príliš veľká, prílohy môžu mať spolu najviac približne 37 MB" if too_large?
    end
  end

  private

  def too_large?
    # objects are sent in base64, which makes them a third bigger
    base64_size = MessageObjectDatum.where(message_object_id: objects.select(:id)).sum(Arel.sql("4 * CEIL(OCTET_LENGTH(blob) / 3.0)"))

    base64_size > MAX_MESSAGE_SIZE
  end

  def validate_data
    validate_uuid_uniqueness
    validate_metadata
    validate_allow_rules
    validate_objects
    validate_with_message_template
  end

  def validate_metadata
    errors.add(:metadata, "No recipient URI") unless all_metadata&.dig("recipient_uri")
    errors.add(:metadata, "No message type") unless all_metadata&.dig("message_type")

    errors.add(:metadata, "Reference ID must be UUID") if all_metadata&.dig("reference_id") && !all_metadata&.dig("reference_id")&.match?(Utils::UUID_PATTERN)
  end

  def validate_allow_rules
    return if errors[:metadata].any?

    unless ::Upvs::ServiceWithFormAllowRule.matching_metadata(all_metadata).where(institution_uri: metadata['recipient_uri']).any?
      errors.add(:metadata, :disallowed_form_for_recipient)
    end
  end
end
