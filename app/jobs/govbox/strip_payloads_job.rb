module Govbox
  # Removes the contents from payloads of messages processed before ProcessMessageJob did it.
  # Started by hand with Govbox::StripPayloadsJob.perform_later after the deploy; restart it from the last logged id.
  class StripPayloadsJob < ApplicationJob
    include GoodJob::ActiveJobExtensions::Concurrency
    include GoodJob::ActiveJobExtensions::InterruptErrors # a worker killed mid-batch, e.g. out of memory, counts as an attempt

    good_job_concurrency_rule(
      label: "Govbox::StripPayloadsJob",
      apply_label: true,
      enqueue_limit: 1,
      perform_limit: 1
    )

    queue_as :later

    retry_on StandardError, wait: :polynomially_longer, attempts: 5

    BATCH_BYTES = 500.megabytes
    PAUSE = 3.minutes
    CANDIDATES = 1000
    MAX_WAL_ARCHIVE_BACKLOG = 5.gigabytes

    def perform(after_id = 0, batch_bytes: BATCH_BYTES, pause: PAUSE)
      # deleting old payloads writes WAL, so wait instead of filling the disk when archiving falls behind
      backlog = wal_archive_backlog
      if backlog && backlog > MAX_WAL_ARCHIVE_BACKLOG
        Rails.logger.warn("Govbox::StripPayloadsJob waits after id #{after_id}, #{describe_backlog(backlog)}")
        return self.class.set(wait: pause).perform_later(after_id, batch_bytes: batch_bytes, pause: pause)
      end

      # pg_column_size reads only the stored size, it never fetches the payload
      candidates = Govbox::Message.processed.where("govbox_messages.id > ?", after_id).order(:id).limit(CANDIDATES)
                                  .pluck(:id, Arel.sql("pg_column_size(govbox_messages.payload)"))
      if candidates.empty?
        Rails.logger.info("Govbox::StripPayloadsJob done after id #{after_id}")
        return
      end

      batch = take_within(candidates, batch_bytes)
      # one payload at a time, a single one can have over 100 MB
      batch.each do |id, _size|
        Govbox::Message.find(id).strip_content!
      rescue StandardError => error
        Rails.logger.error("Govbox::StripPayloadsJob failed at id #{id}: #{error.class}: #{error.message}")
        raise
      end

      last_id = batch.last.first
      Rails.logger.info("Govbox::StripPayloadsJob stripped #{batch.size} payloads (#{batch.sum(&:last)} bytes) up to id #{last_id}")
      self.class.set(wait: pause).perform_later(last_id, batch_bytes: batch_bytes, pause: pause)
    end

    private

    def take_within(candidates, batch_bytes)
      total = 0
      candidates.take_while.with_index do |(_id, size), index|
        total += size
        index.zero? || total <= batch_bytes
      end
    end

    def describe_backlog(backlog)
      backlog.infinite? ? "nothing is archived since the archiver statistics were reset" : "#{backlog} bytes of WAL are not archived yet"
    end

    # Bytes of WAL written but not archived yet, nil when archiving is off or it cannot be read.
    # A crash restart resets pg_stat_archiver, then nothing tells how far behind archiving is until it archives
    # the next segment, so the backlog counts as infinite.
    def wal_archive_backlog
      archive_mode, current, archived, segment_bytes = ActiveRecord::Base.connection.select_rows(<<~SQL).first
        SELECT current_setting('archive_mode'), pg_walfile_name(pg_current_wal_lsn()), last_archived_wal, pg_size_bytes(current_setting('wal_segment_size'))
        FROM pg_stat_archiver
      SQL
      return if archive_mode == "off"
      return Float::INFINITY unless archived&.match?(/\A\h{24}/)

      (wal_segment_number(current, segment_bytes) - wal_segment_number(archived, segment_bytes)) * segment_bytes
    rescue ActiveRecord::StatementInvalid => error
      Rails.logger.warn("Govbox::StripPayloadsJob cannot read the WAL archive backlog: #{error.message}")
      nil
    end

    def wal_segment_number(wal_file_name, segment_bytes)
      wal_file_name[8, 8].hex * (0x1_0000_0000 / segment_bytes) + wal_file_name[16, 8].hex
    end
  end
end
