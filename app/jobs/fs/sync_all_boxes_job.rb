module Fs
  class SyncAllBoxesJob < ApplicationJob
    def perform
      wait = 0
      api_connections_to_sync.find_each do |api_connection|
        SyncApiConnectionJob.set(wait: wait.seconds).perform_later(api_connection)
        wait += api_connection.boxes.merge(boxes_to_sync).count
      end

      BetterUptimeApi.ping_heartbeat('FS_SYNC')
    end

    private

    def api_connections_to_sync
      Fs::ApiConnection.joins(boxes_api_connections: :box)
                       .merge(BoxesApiConnection.active)
                       .merge(boxes_to_sync)
                       .where(tenant_id: Tenant.active.select(:id))
                       .distinct
    end

    def boxes_to_sync
      Fs::Box.active.syncable.with_sent_messages
    end
  end
end
