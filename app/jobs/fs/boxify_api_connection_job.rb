module Fs
  class BoxifyApiConnectionJob < ApplicationJob
    retry_on StandardError, attempts: 3

    def perform(api_connection)
      Box.transaction do
        api_connection.boxify
      end
    rescue Fs::AuthenticationError
      api_connection.mark_authentication_failed!
      Rails.logger.info("Skipping FS boxify for api_connection_id=#{api_connection.id} after authentication failure")
    end
  end
end
