# frozen_string_literal: true

module MessageThreads
  module Bulk
    class ExportsController < ApplicationController
      before_action :set_export, only: %i[show edit update start copy]
      before_action :load_export_context, only: :edit

      def show
        authorize @export

        send_file @export.storage_path, type: 'application/x-zip-compressed', disposition: :download
      rescue
        redirect_back fallback_location: notifications_path, alert: "Export nie je možné stiahnuť."
      end

      def edit
        authorize @export
      end

      def create
        authorize ::Message
        default_settings = Current.user.exports.last&.settings || { default: true } # get settings from previous export
        create_export(params[:message_thread_ids] || [], default_settings)
      end

      def copy
        authorize @export
        create_export(@export.message_thread_ids, @export.settings)
      end

      def update
        authorize @export

        if @export.update_settings(export_params[:settings] || {})
          redirect_to edit_message_threads_bulk_export_path(@export), notice: t("exports.flash.updated")
        else
          load_export_context
          render :edit, status: :unprocessable_content
        end
      end

      def start
        authorize @export

        if params[:export].present?
          unless @export.update_settings(export_params[:settings] || {})
            load_export_context
            return render :edit, status: :unprocessable_content
          end
        end

        return redirect_to edit_message_threads_bulk_export_path(@export), alert: t("exports.flash.already_started") unless @export.start

        redirect_to root_path, notice: t("exports.flash.started")
      end

      private

      def create_export(message_thread_ids, settings)
        filtered_ids = message_thread_policy_scope.where(id: message_thread_ids).pluck(:id)
        export = Current.user.exports.create!(message_thread_ids: filtered_ids, settings: settings)

        redirect_to edit_message_threads_bulk_export_path(export)
      end

      def message_thread_policy_scope
        policy_scope(MessageThread)
      end

      def set_export
        @export = policy_scope(Export).find(params[:id] || params[:export_id])
      end

      def export_params
        params.require(:export).permit(settings: {})
      end

      def load_export_context
        @message_threads = message_thread_policy_scope.where(id: @export.message_thread_ids).includes(:box)
        @message_forms = @message_threads.filter_map { |thread| thread.box.export_form(thread)&.slug }.uniq
        @message_types = Message.where(thread: @message_threads).without_html_visualization.map(&:message_type).uniq.compact
        @export_preview = ExportJob.new.preview(@export, message_threads: @message_threads)
      end
    end
  end
end
