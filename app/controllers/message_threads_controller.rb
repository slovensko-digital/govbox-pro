class MessageThreadsController < ApplicationController
  include MessageThreadsConcern
  include TurboReload

  before_action :set_message_thread, only: %i[show rename update history confirm_unarchive archive mark_read]
  before_action :set_thread_tags, only: %i[show history]
  before_action :set_thread_messages, only: %i[show history confirm_unarchive archive]
  before_action :load_threads, only: %i[index scroll]
  before_action :set_unconfigured_fs_api_connections, only: :index
  before_action :set_subscription, only: :index
  before_action :set_reload

  def index
    authorize MessageThread

    @sticky_note = Current.user.sticky_note
    @fs_api_connection_editable = fs_api_connection_editable?(@sticky_note)
  end

  def show
    authorize @message_thread
  end

  def rename
    authorize @message_thread
  end

  def update
    # currently only title update (rename) expected
    authorize @message_thread

    if @message_thread.rename(message_thread_params)
      redirect_to @message_thread, notice: 'Názov vlákna bol upravený'
    else
      render :rename, status: :unprocessable_content
    end
  end

  def scroll
    authorize MessageThread
  end

  def bulk_actions
    authorize MessageThread

    @count_estimate = params[:count_estimate].presence&.to_i
    @ids = params[:message_thread_ids] || []
  end

  def bulk_merge
    authorize MessageThread
    @ids = params[:message_thread_ids] || []

    message_thread = merge_threads(@ids)
    if message_thread
      redirect_to message_thread_path(message_thread), notice: 'Vlákna boli úspešne spojené'
    elsif message_thread == false
      flash[:alert] = 'Nie je možné spojiť vlákna z rôznych schránok'
      redirect_back_or_to(message_threads_path)
    else
      flash[:alert] = 'Označte zaškrtávacími políčkami minimálne 2 vlákna, ktoré chcete spojiť'
      redirect_back_or_to(message_threads_path)
    end
  end

  def merge_threads(message_thread_ids)
    selected_message_threads = message_thread_policy_scope.where(id: message_thread_ids).order(:last_message_delivered_at)
    return nil if !selected_message_threads || selected_message_threads.size < 2
    return false unless selected_message_threads.map(&:box).uniq.count == 1

    selected_message_threads.merge_threads

    selected_message_threads.first
  end

  def load_threads
    cursor = MessageThreadCollection.init_cursor(search_params[:cursor])

    result =
      MessageThreadCollection.all(
        scope: message_thread_policy_scope.includes(:tags, :box),
        search_permissions: search_permissions,
        query: search_params[:q],
        user_tag_name: Current.user.author_tag&.name,
        cursor: cursor
      )

    @message_threads, @next_cursor, @count_estimate = result.fetch_values(:records, :next_cursor, :count_estimate)
    @next_cursor = MessageThreadCollection.serialize_cursor(@next_cursor)
    @next_page_params = search_params.to_h.merge(cursor: @next_cursor).merge(format: :turbo_stream)
  end

  def history
    authorize @message_thread
  end

  def confirm_unarchive
    authorize @message_thread
  end

  def archive
    authorize @message_thread
    return unless @message_thread.archive(params.require(:archived) == 'true')

    redirect_back_or_to message_threads_path(@message_thread), notice: 'Archivácia vlákna bola úspešne upravená'
  end

  def mark_read
    authorize @message_thread
    @message_thread.mark_all_messages_read
    head :ok
  end

  private

  def fs_api_connection_editable?(sticky_note)
    return false unless sticky_note&.note_type == "fs_authentication_failed"

    api_connection = Current.tenant.api_connections.find_by(id: sticky_note.data["api_connection_id"])
    api_connection.present? && policy([:admin, api_connection]).edit?
  end

  def set_unconfigured_fs_api_connections
    @unconfigured_fs_api_connections = Current.tenant.api_connections.where(type: "Fs::ApiConnection").select do |api_connection|
      !api_connection.credentials_configured? && policy([:admin, api_connection]).init?
    end
  end

  def set_subscription
    return unless params[:q]

    @filter = Current.tenant.filters.where(query: params[:q]).first
    @filter_subscription = Current.user.filter_subscriptions.joins(:filter).where(filter: { query: params[:q] }).first
  end

  def set_message_thread
    @message_thread = message_thread_policy_scope.find(params[:id])
  end

  def message_thread_policy_scope
    policy_scope(MessageThread)
  end

  def search_permissions
    result = { tenant: Current.tenant }
    result[:box] = Current.box if Current.box
    result[:tag_ids] = policy_scope(Tag).pluck(:id)
    result[:accessible_box_ids] = Current.user.accessible_boxes.pluck(:id)
    result
  end

  def message_thread_params
    params.require(:message_thread).permit(:title, :original_title, :merge_uuids, :tag_id, :tags)
  end

  def search_params
    params.permit(:q, :format, cursor: MessageThreadCollection::CURSOR_PARAMS)
  end

  def set_thread_tags
    @thread_tags = helpers.sort_tags(@message_thread.message_threads_tags.only_visible_tags)
  end
end
