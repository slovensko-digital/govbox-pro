# == Schema Information
#
# Table name: tenants
#
#  id                     :bigint           not null, primary key
#  active_until           :datetime
#  api_token_public_key   :string
#  contact_email          :string
#  feature_flags          :string           default([]), is an Array
#  ico                    :string(8)
#  name                   :string           not null
#  outbox_messages_limit  :integer
#  settings               :jsonb            not null
#  signature_request_mode :string           default("signer_group"), not null
#  created_at             :datetime         not null
#  updated_at             :datetime         not null
#
class Tenant < ApplicationRecord
  store_accessor :settings, :agp_api_url, :agp_api_token_private_key, :agp_sub, :agp_webhook_public_key, prefix: true

  has_many :boxes, dependent: :destroy
  has_many :api_connections, dependent: :destroy
  has_many :automation_rules, class_name: "Automation::Rule", dependent: :destroy

  has_many :users, dependent: :destroy

  has_one :all_group
  has_one :signer_group
  has_one :admin_group
  has_many :groups, dependent: :destroy
  has_many :custom_groups
  has_many :user_groups

  has_many :message_templates, dependent: :destroy

  has_one :draft_tag, -> { where(owner_id: nil) }
  has_one :everything_tag
  has_one :inbox_tag
  has_one :signature_requested_tag
  has_one :signed_tag
  has_one :signed_externally_tag
  has_one :archived_tag
  has_one :problem_tag
  has_one :submitted_tag
  has_one :submission_error_tag
  has_one :unprocessable_tag
  has_one :validation_warning_tag
  has_one :validation_error_tag
  has_many :tags, dependent: :destroy
  has_many :signature_requested_from_tags
  has_many :signed_by_tags
  has_many :simple_tags

  has_many :filters
  has_many :filter_subscriptions
  has_many :automation_webhooks, class_name: "Automation::Webhook", dependent: :destroy
  has_many :agp_bundles, class_name: "Agp::Bundle", dependent: :destroy
  has_many :message_threads, through: :boxes
  has_many :messages, through: :message_threads

  after_create :create_default_objects

  validates :name, presence: true, uniqueness: true
  validates_uniqueness_of :ico, allow_nil: true

  validates :contact_email, format: { with: URI::MailTo::EMAIL_REGEXP, message: "must be valid" }, allow_blank: true
  validates :ico, format: { with: /\A\d{8}\z/, message: "must be 8 digits" }, allow_blank: true

  validate :validate_api_token_public_key_format, unless: -> { api_token_public_key.nil? }
  validate :validate_agp_api_token_private_key_format, unless: -> { settings_agp_api_token_private_key.nil? }
  validate :validate_agp_webhook_public_key_format, unless: -> { settings_agp_webhook_public_key.nil? }

  ALL_FEATURE_FLAGS = [:audit_log, :archive, :api, :message_draft_import, :fs_api, :fs_sync, :upvs, :fs_pdf_visualization, :fs_html_visualization, :fs_hotfixes, :autogram_portal]

  PDF_SIGNATURE_FORMATS = %w[PAdES XAdES CAdES]
  SIGNATURE_REQUEST_MODES = %w[signer_group author].freeze

  validates :signature_request_mode, inclusion: { in: SIGNATURE_REQUEST_MODES }

  scope :active, -> { where("active_until IS NULL OR active_until > ?", Time.current) }

  def active?
    active_until.nil? || active_until > Time.current
  end

  def agp_api_url
    settings_agp_api_url.presence || ENV.fetch("AGP_API_URL", nil).presence
  end

  def agp_api_token_private_key
    return settings_agp_api_token_private_key if settings_agp_api_token_private_key.present?

    encoded_private_key = ENV.fetch("AGP_API_TOKEN_PRIVATE_KEY", nil).presence
    return if encoded_private_key.blank?

    Base64.decode64(encoded_private_key)
  end

  def agp_sub
    settings_agp_sub.presence || ENV.fetch("AGP_API_SUB", "1")
  end

  def agp_webhook_public_key
    normalize_pem(settings_agp_webhook_public_key.presence || ENV.fetch("AGP_WEBHOOK_PUBLIC_KEY", nil).presence)
  end

  def agp_signing_enabled?
    feature_enabled?(:autogram_portal) && agp_api_url.present? && agp_api_token_private_key.present? && agp_sub.present?
  end

  def agp_origin
    uri = URI.parse(agp_api_url.to_s)
    return unless uri.is_a?(URI::HTTP) && uri.host.present?

    port = ":#{uri.port}" unless uri.port == uri.default_port
    "#{uri.scheme}://#{uri.host}#{port}"
  rescue URI::InvalidURIError
    nil
  end

  def set_pdf_signature_format(pdf_signature_format)
    raise "Unknown pdf_signature_format #{pdf_signature_format}" unless pdf_signature_format.in? PDF_SIGNATURE_FORMATS

    self.settings["pdf_signature_format"] = pdf_signature_format
    save!
  end

  def signature_settings
    pdf_signature_format = if PDF_SIGNATURE_FORMATS.include?(settings["pdf_signature_format"])
      settings["pdf_signature_format"]
    else
      PDF_SIGNATURE_FORMATS[0]
    end

    settings.slice("signature_with_timestamp").merge!({"pdf_signature_format" => pdf_signature_format})
  end

  def draft_tag!
    draft_tag || raise(ActiveRecord::RecordNotFound, "`DraftTag` not found in tenant: #{id}")
  end

  def signed_externally_tag!
    signed_externally_tag || raise(ActiveRecord::RecordNotFound, "`SignedExternallyTag` not found in tenant: #{id}")
  end

  def signature_requested_tag!
    signature_requested_tag || raise(ActiveRecord::RecordNotFound, "`SignatureRequestedTag` not found in tenant: #{id}")
  end

  def signed_tag!
    signed_tag || raise(ActiveRecord::RecordNotFound, "`SignedTag` not found in tenant: #{id}")
  end

  def user_signature_tags
    tags.where(type: %w[SignatureRequestedFromTag SignedByTag])
  end

  def unprocessable_tag!
    unprocessable_tag || raise(ActiveRecord::RecordNotFound, "`UnprocessableTag` not found in tenant: #{id}")
  end

  def submission_error_tag!
    submission_error_tag || raise(ActiveRecord::RecordNotFound, "`SubmissionErrorTag` not found in tenant: #{id}")
  end

  def problem_tag!
    problem_tag || raise(ActiveRecord::RecordNotFound, "`ProblemTag` not found in tenant: #{id}")
  end

  def outbox_messages_limit_exceeded?(extra_messages_count: 1)
    return false unless outbox_messages_limit

    messages.outbox.count + extra_messages_count > outbox_messages_limit
  end

  def remaining_outbox_messages_count
    return unless outbox_messages_limit

    [outbox_messages_limit - messages.outbox.count, 0].max
  end

  def feature_enabled?(feature)
    raise "Unknown feature #{feature}" unless feature.in? ALL_FEATURE_FLAGS

    feature.to_s.in? feature_flags
  end

  def enable_feature(feature, force: false)
    raise "Unknown feature #{feature}" if !force && !(feature.in? list_available_features)
    raise "Feature already enabled" if feature.to_s.in? feature_flags

    feature_flags << feature
    save!
  end

  def disable_feature(feature, force: false)
    raise "Unknown feature #{feature}" if !force && !(feature.in? list_available_features)
    raise "Feature not enabled" unless feature.to_s.in? feature_flags

    feature_flags.delete_if { |f| f == feature.to_s }
    save!
  end

  def list_available_features
    env_flags = ENV.fetch("TENANT_AVAILABLE_FEATURE_FLAGS", nil)
    return [] if env_flags.blank?

    parsed_flags = env_flags.split(",").map(&:strip).map(&:to_sym)
    invalid_flags = parsed_flags - ALL_FEATURE_FLAGS
    Rails.logger.warn("Unknown feature flags configured: #{invalid_flags.join(", ")}") if invalid_flags.any?
    parsed_flags & ALL_FEATURE_FLAGS
  end

  def list_all_features
    ALL_FEATURE_FLAGS
  end

  def make_admins_see_everything!
    everything_tag.groups << admin_group
  end

  def self.create_with_admin!(tenant_params, admin_params)
    tenant = create!(name: tenant_params[:name])
    admin = tenant.users.create!(admin_params)
    tenant.admin_group.users << admin
    tenant
  end

  private

  def create_default_objects
    create_all_group!(name: "all")
    create_admin_group!(name: "admins", can_manage_access_tags: true)
    create_signer_group!(name: "signers")

    create_draft_tag!(name: "Rozpracované", visible: true)
    create_everything_tag!(name: "Všetky správy", visible: false)
    create_inbox_tag!(name: "Doručené", visible: false)
    create_archived_tag!(name: "Archivované", color: "green", icon: "archive-box", visible: true)
    create_signature_requested_tag!(name: "Na podpis", visible: true, color: "yellow", icon: "pencil")
    create_signed_tag!(name: "Podpísané", visible: true, color: "green", icon: "fingerprint")
    signer_group.create_signature_requested_tag!
    create_signed_externally_tag!(name: "Externe podpísané", visible: false, color: "purple", icon: "shield-check")
    create_problem_tag!(name: 'Problémové', color: 'red', icon: 'exclamation-triangle')
    create_submitted_tag!(name: 'Odoslané na spracovanie')
    create_submission_error_tag!(name: 'Chyba pri odoslaní', color: 'red', icon: 'exclamation-triangle')
    create_unprocessable_tag!(name: 'Chybné', color: 'red', icon: 'exclamation-triangle')
    create_validation_error_tag!(name: "Chybné údaje", color: 'red', icon: "exclamation-triangle")
    create_validation_warning_tag!(name: "Upozornenia", color: "orange", icon: "exclamation-triangle")

    make_admins_see_everything!
  end

  def validate_api_token_public_key_format
    key = OpenSSL::PKey::RSA.new(api_token_public_key)

    if key.private?
      errors.add(:api_token_public_key, :public_key_is_private)
    elsif key.n.num_bits != 2048
      errors.add(:api_token_public_key, :public_key_invalid_bits, current_bits: key.n.num_bits)
    end
  rescue OpenSSL::PKey::RSAError, TypeError
    errors.add(:api_token_public_key, :public_key_invalid_format)
  end

  def validate_agp_api_token_private_key_format
    key = OpenSSL::PKey::RSA.new(settings_agp_api_token_private_key)

    if !key.private?
      errors.add(:settings_agp_api_token_private_key, :private_key_missing)
    elsif key.n.num_bits != 2048
      errors.add(:settings_agp_api_token_private_key, :private_key_invalid_bits, current_bits: key.n.num_bits)
    end
  rescue OpenSSL::PKey::RSAError, TypeError
    errors.add(:settings_agp_api_token_private_key, :private_key_invalid_format)
  end

  def validate_agp_webhook_public_key_format
    key = OpenSSL::PKey::EC.new(settings_agp_webhook_public_key)

    errors.add(:settings_agp_webhook_public_key, :public_key_is_private) if key.private?
  rescue OpenSSL::PKey::PKeyError, ArgumentError
    errors.add(:settings_agp_webhook_public_key, :public_key_invalid_format)
  end

  def normalize_pem(value)
    value&.gsub("\\n", "\n")
  end
end
