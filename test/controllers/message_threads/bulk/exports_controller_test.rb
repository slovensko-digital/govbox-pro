require 'test_helper'
require 'helpers/message_query_helper'

module MessageThreads
  module Bulk
    class ExportsControllerTest < ActionController::TestCase
      include ActiveJob::TestHelper
      include MessageQueryHelper
      tests MessageThreads::Bulk::ExportsController
      fixtures :users, :boxes

      setup do
        Current.user = users(:basic)
        session[:login_expires_at] = Time.now + 1.day
        session[:user_id] = Current.user.id
        session[:tenant_id] = Current.user.tenant_id
        session[:box_id] = boxes(:ssd_main).id
        @export = Export.create!(user: Current.user, message_thread_ids: [1,2], settings: { 'summary' => true, 'messages' => true, 'templates' => { 'default' => 'A', 'x' => 'Y' } })
      end

      def start_path
        message_threads_bulk_export_start_path(@export)
      end

      test 'start succeeds with existing valid settings when no new settings posted' do
        post :start, params: { export_id: @export.id }
        assert_redirected_to root_path
      end

      test 'start with partial settings merges them and starts when valid' do
        post :start, params: { export_id: @export.id, export: { settings: { 'messages' => '0' } } }
        assert_redirected_to root_path
        @export.reload
        assert_equal true, @export.settings['summary'], 'untouched summary stays true after merge'
        assert_equal false, @export.settings['messages'], 'explicit zero disables messages'
        assert_equal({ 'default' => 'A', 'x' => 'Y' }, @export.settings['templates'], 'unsubmitted nested settings are preserved')
      end

      test 'start fails when invalid (no summary, no messages) after merge' do
        @export.update!(settings: { 'summary' => false, 'messages' => true })
        post :start, params: { export_id: @export.id, export: { settings: { 'messages' => '0' } } }
        assert_response :unprocessable_content
        @export.reload
        assert_equal true, @export.settings['messages'], 'invalid combination should not persist (messages should remain true)'
      end

      test 'start fails when both options set to zero in single request' do
        assert @export.settings['summary']
        assert @export.settings['messages']
        post :start, params: { export_id: @export.id, export: { settings: { 'summary' => '0', 'messages' => '0' } } }
        assert_response :unprocessable_content
      end

      test 'start enqueues job and creates notification' do
        user = @export.user
        count_before = user.notifications.count
        assert_enqueued_with(job: ExportJob) do
          post :start, params: { export_id: @export.id }
        end
        assert_equal count_before + 1, user.notifications.count
        started_types = user.notifications.where(export: @export).pluck(:type)
        assert_includes started_types, 'Notifications::ExportStarted'

        perform_enqueued_jobs

        finished_types = user.notifications.where(export: @export).pluck(:type)
        assert_equal count_before + 2, finished_types.size
        assert_includes finished_types, 'Notifications::ExportFinished'
      end

      test 'invalid start does not persist invalid combination' do
        post :start, params: { export_id: @export.id, export: { settings: { 'summary' => '0', 'messages' => '0' } } }
        assert_response :unprocessable_content
        @export.reload
        refute(@export.settings['summary'] == false && @export.settings['messages'] == false)
      end

      test 'update persists message_direction setting' do
        patch :update, params: { id: @export.id, export: { settings: { 'summary' => '1', 'message_direction' => 'outbox' } } }
        assert_equal 'outbox', @export.reload.settings['message_direction']
      end

      test 'start with message_direction inbox enqueues ExportJob' do
        assert_enqueued_with(job: ExportJob) do
          post :start, params: { export_id: @export.id, export: { settings: { 'messages' => '1', 'default' => '1', 'message_direction' => 'inbox' } } }
        end
      end

      test 'edit renders message_direction radio buttons' do
        get :edit, params: { id: @export.id }
        assert_select "input[type=radio][name='export[settings][message_direction]']", count: 3
      end

      test 'edit renders date range inputs' do
        get :edit, params: { id: @export.id }
        assert_select "input[type=date][name='export[settings][delivered_at_from]']", count: 1
        assert_select "input[type=date][name='export[settings][delivered_at_to]']", count: 1
      end

      test 'edit renders hidden unchecked-value fields for settings checkboxes' do
        get :edit, params: { id: @export.id }
        %w[summary messages originals pdf default].each do |flag|
          assert_select "input[type=hidden][name='export[settings][#{flag}]'][value='0']", count: 1
        end
      end

      test 'edit enables original format for settings saved before the option existed' do
        get :edit, params: { id: @export.id }
        assert_select "input[type=checkbox][name='export[settings][originals]'][checked]", count: 1
      end

      test 'edit does not query FS forms for UPVS threads' do
        thread = message_threads(:ssd_main_general)
        @export.update!(message_thread_ids: [thread.id])

        Fs::Form.stub(:find_by, ->(**) { flunk 'UPVS export must not look up FS forms' }) do
          get :edit, params: { id: @export.id }
        end

        assert_response :success
      end

      test 'start saves PDF only settings and enqueues the export' do
        assert_enqueued_with(job: ExportJob) do
          post :start, params: { export_id: @export.id, export: { settings: { 'originals' => '0', 'pdf' => '1' } } }
        end
        assert_redirected_to root_path
        assert_equal false, @export.reload.settings['originals']
        assert_equal true, @export.settings['pdf']
      end

      test 'start rejects messages without a format and does not enqueue an export' do
        assert_no_enqueued_jobs(only: ExportJob) do
          post :start, params: { export_id: @export.id, export: { settings: { 'originals' => '0', 'pdf' => '0' } } }
        end
        assert_response :unprocessable_content
        assert_select "input[type=checkbox][name='export[settings][originals]'][checked]", count: 0
      end

      test 'update persists delivered_at_from date setting' do
        patch :update, params: { id: @export.id, export: { settings: { 'summary' => '1', 'delivered_at_from' => '2025-01-01' } } }
        assert_equal "2025-01-01", @export.reload.settings['delivered_at_from']
      end

      test 'update persists delivered_at_to date setting' do
        patch :update, params: { id: @export.id, export: { settings: { 'summary' => '1', 'delivered_at_to' => '2025-06-30' } } }
        assert_equal "2025-06-30", @export.reload.settings['delivered_at_to']
      end

      test 'update with from > to returns unprocessable_content' do
        patch :update, params: { id: @export.id, export: { settings: { 'summary' => '1', 'delivered_at_from' => '2025-06-30', 'delivered_at_to' => '2025-01-01' } } }
        assert_response :unprocessable_content
      end

      test 'start with date range enqueues ExportJob' do
        assert_enqueued_with(job: ExportJob) do
          post :start, params: { export_id: @export.id, export: { settings: { 'messages' => '1', 'default' => '1', 'delivered_at_from' => '2025-01-01', 'delivered_at_to' => '2025-06-30' } } }
        end
      end

      test 'update with a complete form payload stores exactly the submitted settings' do
        patch :update, params: { id: @export.id, export: { settings: { 'summary' => '1', 'messages' => '1', 'pdf' => '0', 'default' => '1', 'message_direction' => 'outbox', 'delivered_at_from' => '', 'delivered_at_to' => '', 'by_form' => { 'DPHv20' => '0' }, 'templates' => { 'default' => 'A', 'x' => 'Y' } } } }
        assert_redirected_to edit_message_threads_bulk_export_path(@export)
        assert_equal({ 'summary' => true, 'messages' => true, 'pdf' => false, 'default' => true, 'message_direction' => 'outbox', 'delivered_at_from' => nil, 'delivered_at_to' => nil, 'by_form' => { 'DPHv20' => false }, 'templates' => { 'default' => 'A', 'x' => 'Y' } }, @export.reload.settings)
      end

      test 'update preserves per-form settings not present in submission' do
        @export.update!(settings: { 'summary' => true, 'messages' => true, 'by_form' => { 'DPHv20' => true }, 'templates' => { 'default' => 'A', 'DPHv20' => 'DPH TPL' } })
        patch :update, params: { id: @export.id, export: { settings: { 'summary' => '1', 'messages' => '1', 'templates' => { 'default' => 'A' } } } }
        @export.reload
        assert_equal true, @export.settings.dig('by_form', 'DPHv20'), 'by_form toggle for absent form is preserved'
        assert_equal 'DPH TPL', @export.settings.dig('templates', 'DPHv20'), 'template for absent form is preserved'
      end

      test 'update with explicit zero disables a per-form toggle' do
        @export.update!(settings: { 'summary' => true, 'messages' => true, 'by_form' => { 'DPHv20' => true } })
        patch :update, params: { id: @export.id, export: { settings: { 'summary' => '1', 'messages' => '1', 'by_form' => { 'DPHv20' => '0' } } } }
        assert_equal false, @export.reload.settings.dig('by_form', 'DPHv20'), 'explicit zero takes effect on merge'
      end

      test 'create inherits settings from last created export' do
        user = @export.user
        @export.update!(settings: { 'summary' => true, 'messages' => true, 'message_direction' => 'inbox' })

        Export.create!(user: user, message_thread_ids: [], settings: { 'summary' => true, 'messages' => true, 'originals' => false, 'pdf' => true, 'message_direction' => 'outbox', 'templates' => { 'default' => 'A', 'x' => 'Y' } })

        post :create, params: { message_thread_ids: [] }
        new_export = user.exports.order(:id).last
        assert_redirected_to edit_message_threads_bulk_export_path(new_export)
        assert_equal 'outbox', new_export.settings['message_direction'], 'new export inherits last created export'
        assert_equal true, new_export.settings['summary']
        assert_equal true, new_export.settings['messages']
        assert_equal false, new_export.settings['originals']
        assert_equal true, new_export.settings['pdf']
        assert_equal({ 'default' => 'A', 'x' => 'Y' }, new_export.settings['templates'])
      end

      test 'create stores each selected thread once' do
        thread = message_threads(:ssd_main_general)
        assert_operator thread.messages.count, :>, 1

        post :create, params: { message_thread_ids: [thread.id] }

        assert_equal [thread.id], users(:basic).exports.order(:id).last.message_thread_ids
      end

      test 'edit previews messages without loading their HTML visualizations' do
        @export.update!(message_thread_ids: [message_threads(:ssd_main_general).id], settings: { 'messages' => true, 'pdf' => true, 'default' => true })

        queries = queries_loading_html_visualization { get :edit, params: { id: @export.id } }

        assert_response :success
        assert_empty queries
      end

      test 'edit previews each message under its thread followed by its files' do
        thread = message_threads(:ssd_main_general)
        @export.update!(message_thread_ids: [thread.id], settings: { 'messages' => true, 'default' => true, 'message_direction' => 'inbox', 'templates' => { 'default' => '{{ sprava.id }}/{{ subor.nazov }}' } })

        get :edit, params: { id: @export.id }

        rows = css_select('#export-preview tbody tr').map { |row| row.text.squish }
        assert_includes rows.first, thread.title
        assert_includes rows.second, messages(:ssd_main_general_one).title, 'the earliest message comes first'
        assert_includes rows.last, messages(:ssd_main_general_three).title, 'the latest message comes last'
        { ssd_main_general_one: :ssd_main_general_one_attachment, ssd_main_general_two: :ssd_main_general_two_form, ssd_main_fs_one: :ssd_main_fs_one_form }.each do |message_name, object_name|
          message = messages(message_name)
          index = rows.index { |row| row.include?(message.title) }
          assert_includes rows[index + 1], "#{message.id}/#{message_objects(object_name).name}"
        end
      end

      test 'edit lists a selected thread even when none of its messages match the filters' do
        thread = message_threads(:ssd_main_general)
        @export.update!(message_thread_ids: [thread.id], settings: { 'messages' => true, 'default' => true, 'delivered_at_from' => '2999-01-01' })

        get :edit, params: { id: @export.id }

        rows = css_select('#export-preview tbody tr').map { |row| row.text.squish }
        assert_equal 1, rows.size
        assert_includes rows.first, thread.title
      end

      test 'edit loads the messages and files of each thread once' do
        @export.update!(message_thread_ids: [message_threads(:ssd_main_general).id], settings: { 'messages' => true, 'default' => true })

        statements = []
        ActiveSupport::Notifications.subscribed(->(*, payload) { statements << payload[:sql] }, 'sql.active_record') do
          get :edit, params: { id: @export.id }
        end

        assert_equal 1, statements.grep(/FROM "messages" WHERE "messages"\."message_thread_id" = /).size, 'messages of the thread'
        assert_equal 1, statements.grep(/FROM "message_objects" WHERE "message_objects"\."message_id"/).size, 'files of the messages'
      end

      test 'edit previews a PDF of a form that has an HTML visualization' do
        message_objects(:ssd_main_general_two_form).update!(name: 'vizualizovany.xml')
        @export.update!(message_thread_ids: [message_threads(:ssd_main_general).id], settings: { 'messages' => true, 'originals' => false, 'pdf' => true, 'default' => true, 'templates' => { 'default' => '{{ subor.nazov }}' } })

        get :edit, params: { id: @export.id }

        assert_select 'code', text: 'vizualizovany.pdf', count: 1
      end

      test 'edit previews no PDF of a form whose HTML visualization is blank' do
        message_objects(:ssd_main_general_two_form).update!(name: 'vizualizovany.xml')
        messages(:ssd_main_general_two).update!(html_visualization: " \n ")
        @export.update!(message_thread_ids: [message_threads(:ssd_main_general).id], settings: { 'messages' => true, 'originals' => false, 'pdf' => true, 'default' => true, 'templates' => { 'default' => '{{ subor.nazov }}' } })

        get :edit, params: { id: @export.id }

        assert_select 'code', text: 'vizualizovany.pdf', count: 0
      end

      test 'edit offers a template for every message type in the selected threads' do
        messages(:ssd_main_general_one).update!(metadata: { 'edesk_class' => 'POSTA' })
        messages(:ssd_main_general_two).update!(metadata: { 'fs_message_type' => 'ED_DELIVERY_REPORT' })
        @export.update!(message_thread_ids: [message_threads(:ssd_main_general).id], settings: { 'messages' => true, 'default' => true })

        get :edit, params: { id: @export.id }

        %w[POSTA ED_DELIVERY_REPORT].each do |type|
          assert_select "input[type=checkbox][name='export[settings][by_type][#{type}]']", count: 1
        end
      end

      test 'create uses defaults when user has no exports' do
        user = @export.user
        user.exports.delete_all
        post :create, params: { message_thread_ids: [] }
        new_export = user.exports.order(:id).last
        assert_equal true, new_export.settings['default']
      end

      test 'start of a started export does not start it again' do
        @export.start

        assert_no_enqueued_jobs(only: ExportJob) do
          post :start, params: { export_id: @export.id }
        end
        assert_redirected_to edit_message_threads_bulk_export_path(@export)
      end

      test 'start of a started export keeps its settings' do
        @export.start

        assert_no_enqueued_jobs(only: ExportJob) do
          post :start, params: { export_id: @export.id, export: { settings: { 'messages' => '0' } } }
        end
        assert_response :unprocessable_content
        assert_equal true, @export.reload.settings['messages']
      end

      test 'update of a started export keeps its settings' do
        @export.start

        patch :update, params: { id: @export.id, export: { settings: { 'messages' => '0' } } }

        assert_response :unprocessable_content
        assert_equal true, @export.reload.settings['messages']
      end

      test 'edit of a started export shows its settings read-only and offers a new export' do
        @export.start

        get :edit, params: { id: @export.id }

        assert_select "fieldset[disabled] input[type=checkbox][name='export[settings][messages]']", count: 1
        assert_select "button[formaction='#{start_path}']", count: 0
        assert_select "form[action='#{message_threads_bulk_export_copy_path(@export)}'] button", text: 'Nový export s týmito nastaveniami'
      end

      test 'edit of an export that was not started offers to start it' do
        get :edit, params: { id: @export.id }

        assert_select 'fieldset[disabled]', count: 0
        assert_select "button[formaction='#{start_path}']", count: 1
      end

      test 'copy of an export of another user is not found' do
        other_export = Export.create!(user: users(:basic_two), message_thread_ids: [message_threads(:ssd_main_general).id], settings: { 'summary' => true })

        assert_no_difference -> { Export.count } do
          assert_raises(ActiveRecord::RecordNotFound) do
            post :copy, params: { export_id: other_export.id }
          end
        end
      end

      test 'copy creates a new export with the same settings and the threads the user can still see' do
        visible_thread = message_threads(:ssd_main_general)
        @export.update!(message_thread_ids: [visible_thread.id, message_threads(:solver_main_general_agenda).id])
        @export.start

        post :copy, params: { export_id: @export.id }

        copy = Current.user.exports.order(:id).last
        assert_redirected_to edit_message_threads_bulk_export_path(copy)
        assert_not_equal @export.id, copy.id
        assert_equal @export.reload.settings, copy.settings
        assert_equal [visible_thread.id], copy.message_thread_ids
        assert_nil copy.started_at
      end
    end
  end
end
