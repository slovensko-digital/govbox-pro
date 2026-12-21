# frozen_string_literal: true

module Fs
  class AuthenticationError < StandardError; end

  class Api
    class PdfVisualizationUnavailable < StandardError; end
    class PdfVisualizationTooLarge < StandardError; end

    # The FS API makes only a few PDFs at a time and tells when it has a free slot again
    class PdfVisualizationBusy < PdfVisualizationUnavailable
      attr_reader :retry_after

      def initialize(message = nil, retry_after:)
        super(message)
        @retry_after = retry_after
      end
    end

    AUTHENTICATION_ERROR_STATUSES = [401, 403].freeze
    # FS API answers 502 "Temporary PFS error: ..." when the FS does not answer, e.g. during its outage
    TEMPORARY_ERROR_STATUS = 502
    TEMPORARY_ERROR_MESSAGE = "Temporary PFS error"
    HTTP_TIMEOUT = 900
    PDF_VISUALIZATION_TIMEOUT = 240
    # How many times a caller with nobody waiting on it asks a busy FS API
    PDF_VISUALIZATION_ATTEMPTS = 10
    PDF_VISUALIZATION_INTERACTIVE_TIMEOUT = 50
    DEFAULT_HANDLER = Faraday.new(request: { timeout: HTTP_TIMEOUT })

    attr_accessor :obo, :obo_without_delegate

    def initialize(url, api_connection: nil, box: nil, handler: DEFAULT_HANDLER)
      @url = url
      @handler = handler

      api_connection ||= box&.api_connection
      @sub = api_connection&.sub
      @api_token_private_key = api_connection ? OpenSSL::PKey::RSA.new(api_connection.api_token_private_key) : nil
      @fs_credentials = api_connection ? "#{api_connection.settings_username}:#{api_connection.settings_password}" : nil

      initialize_obo(box, api_connection: api_connection) if box
    end

    def fetch_forms(**args)
      request(:get, "forms", **args)
    end

    def get_form_attachment(identifier)
      request(:get, "form-attachments/#{CGI.escape(identifier)}")
    end

    def parse_form(content)
      request(:post, "forms/parse", { content: Base64.strict_encode64(content) })[:body]
    end

    # Asks once, a caller with nobody waiting on it asks again after PdfVisualizationBusy#retry_after.
    def pdf_visualization(form_identifier, content, in_background: false)
      asked_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      response = @handler.post(
        "#{@url}/api/v1/pdf-visualizations",
        { form_identifier: form_identifier, content: Base64.strict_encode64(content) },
        jwt_header
      ) { |request| request.options.timeout = in_background ? PDF_VISUALIZATION_TIMEOUT : PDF_VISUALIZATION_INTERACTIVE_TIMEOUT }
      return response.body if response.status == 200 && response.headers["content-type"].to_s.include?("application/pdf")

      Rails.logger.warn("FS PDF visualization of #{form_identifier} failed with #{response.status}: #{response.body.to_s.truncate(500)}")
      raise PdfVisualizationTooLarge, response.body.to_s.truncate(500) if response.status == 413
      return nil unless response.status == 503

      raise PdfVisualizationBusy.new("FS API is busy visualizing #{form_identifier}", retry_after: pdf_visualization_retry_after(response, asked_at))
    rescue Faraday::Error => error
      Rails.logger.warn("FS PDF visualization of #{form_identifier} failed with #{error.class}: #{error.message}")
      raise PdfVisualizationUnavailable, "#{error.class}: #{error.message}"
    end

    def get_public_key(**args)
      @fs_public_key ||= request(:get, "public-key")[:body]["public_key_b64"]
    end

    def get_subjects
      request(:get, "subjects", {}, jwt_header.merge(fs_credentials_header))[:body]
    end

    def fetch_sent_messages(page: 1, count: 100, obo: @obo)
      request(:get, "sent-messages?page=#{page}&per_page=#{count}", {}, jwt_header(obo).merge(fs_credentials_header))[:body]
    end

    def fetch_sent_message(message_id, obo: @obo)
      request(:get, "sent-messages/#{CGI.escape(message_id)}", {}, jwt_header(obo).merge(fs_credentials_header))[:body]
    end

    def fetch_received_messages(sent_message_id: nil, page: 1, count: 100, from: nil, to: nil, obo: @obo)
      query = { sent_message_id: sent_message_id, page: page, per_page: count, from: from, to: to }.compact.to_query

      request(:get, "received-messages?#{query}", {}, jwt_header(obo).merge(fs_credentials_header))[:body]
    end

    def fetch_received_message(message_id, obo: @obo)
      request(:get, "received-messages/#{CGI.escape(message_id)}", {}, jwt_header(obo).merge(fs_credentials_header))[:body]
    end

    def post_validation(form_identifier, content)
      request(:post, "validations", {
        form_identifier: form_identifier,
        content: content,
        skip_attachment_validation: true
      }.to_json, jwt_header.merge({"Content-Type": "application/json"}), accept_negative: true)
    end

    def delete_validation(validation_id)
      request(:delete, "validations/#{validation_id}", {}, jwt_header, accept_negative: true)
    end

    def post_submission(form_identifier, content, attachments: [], allow_warn_status: true, message_uuid:, form_object_uuid:, is_signed: true, mime_type: 'application/vnd.etsi.asic-e+zip', obo: @obo)
      request(:post, "submissions", {
        message_container_message_id: message_uuid,
        message_container_form_object_id: form_object_uuid,
        is_signed: is_signed,
        mime_type: mime_type,
        form_identifier: form_identifier,
        content: content,
        allow_warn_status: allow_warn_status,
        attachments: attachments
      }.to_json, jwt_header(obo).merge(fs_credentials_header).merge({"Content-Type": "application/json"}))
    end

    def submission_url
      "#{@url}/api/v1/submissions"
    end

    def delete_submission(submission_id)
      request(:delete, "submissions/#{submission_id}", {}, jwt_header)
    end

    def get_location(location_header)
      request_url(:get, location_header, {}, jwt_header, accept_negative: true)
    end

    private

    def initialize_obo(box, api_connection:)
      @obo_without_delegate = "#{box.settings_subject_id}:#{box.settings_dic}"
      delegate_id = box.boxes_api_connections.find_by(api_connection: api_connection).settings_delegate_id
      @obo = @obo_without_delegate + ( delegate_id ? ":#{delegate_id}" : "")
    end

    def jwt_header(obo = nil)
      token = JWT.encode({
          sub: @sub,
          exp: 5.minutes.from_now.to_i,
          jti: SecureRandom.uuid
        }.merge(obo ? {obo: obo} : {}),
        @api_token_private_key,
        'RS256'
      )

      { "Authorization": "Bearer #{token}" }
    end

    def fs_credentials_header
      key = OpenSSL::PKey::RSA.new(Base64.decode64 get_public_key)
      token = Base64.strict_encode64 key.encrypt(Base64.strict_encode64 @fs_credentials)

      { "X-FS-Authorization": "Bearer #{token}" }
    end

    def request(method, path, *args, accept_negative: false)
      request_url(method, "#{@url}/api/v1/#{path}", *args, accept_negative: accept_negative)
    end

    def request_url(method, path, *args, accept_negative: false)
      response = @handler.public_send(method, path, *args)
      raise AuthenticationError, response_body(response) if !accept_negative && authentication_error_response?(response)
      raise TemporaryError, response_body(response) if !accept_negative && temporary_error_response?(response)

      structure = response.body.empty? ? nil : JSON.parse(response.body)
    rescue StandardError => error
      handle_response_error(error) || raise(error)
    else
      raise StandardError.new(response.body) if !accept_negative && response.status != 404 && response.status > 400
      return {
        status: response.status,
        body: structure,
        headers: response.headers
      }
    end

    def pdf_visualization_retry_after(response, asked_at)
      waited = Process.clock_gettime(Process::CLOCK_MONOTONIC) - asked_at
      [(response.headers["retry-after"] || 30).to_i - waited, 0].max.ceil
    end

    def handle_response_error(error)
      return unless error.respond_to?(:response) && error.response

      response = error.response
      raise AuthenticationError, response_body(response) if authentication_error_response?(response)
      raise TemporaryError, response_body(response) if temporary_error_response?(response)
      raise StandardError, response_body(response)
    end

    def authentication_error_response?(response)
      response_status(response).in?(AUTHENTICATION_ERROR_STATUSES)
    end

    def temporary_error_response?(response)
      return false unless response_status(response) == TEMPORARY_ERROR_STATUS

      body = JSON.parse(response_body(response).to_s)
      body.is_a?(Hash) && body["message"].to_s.start_with?(TEMPORARY_ERROR_MESSAGE)
    rescue JSON::ParserError
      false
    end

    def response_status(response)
      response.respond_to?(:status) ? response.status : response[:status]
    end

    def response_body(response)
      response.respond_to?(:body) ? response.body : response[:body]
    end
  end
end
