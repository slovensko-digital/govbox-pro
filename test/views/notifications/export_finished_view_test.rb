require "test_helper"

class Notifications::ExportFinishedViewTest < ActionView::TestCase
  test "lists the PDFs the export skipped and offers to try again later" do
    notification = export_finished(skipped_pdf_paths: %w[a.pdf b.pdf])

    render partial: "notifications/export_finisheds/export_finished", locals: { notification: notification }

    assert_includes rendered, "a.pdf"
    assert_includes rendered, "b.pdf"
    assert_select "form[action=?]", message_threads_bulk_export_copy_path(notification.export), 1,
                  "a started export cannot be edited, trying again starts a copy of it"
    assert_includes rendered, "príliš veľké", "trying again does not help a form too large for a PDF"
  end

  test "says the originals of the skipped PDFs are in the export" do
    notification = export_finished(skipped_pdf_paths: %w[a.pdf])

    render partial: "notifications/export_finisheds/export_finished", locals: { notification: notification }

    assert_includes rendered, "v exporte sú len ich originály"
  end

  test "does not promise originals the export was made without" do
    notification = export_finished(skipped_pdf_paths: %w[a.pdf], settings: { "messages" => true, "originals" => false, "pdf" => true })

    render partial: "notifications/export_finisheds/export_finished", locals: { notification: notification }

    assert_includes rendered, "v exporte chýbajú"
    assert_not_includes rendered, "originály"
    assert_not_includes rendered, "v origináli"
  end

  test "keeps a long list of skipped PDFs short" do
    notification = export_finished(skipped_pdf_paths: (1..7).map { |number| "#{number}.pdf" })

    render partial: "notifications/export_finisheds/export_finished", locals: { notification: notification }

    assert_includes rendered, "5.pdf"
    assert_not_includes rendered, "6.pdf"
    assert_includes rendered, "a ďalšie (2)"
  end

  test "says until when the export can be downloaded" do
    notification = export_finished(finalized_at: Time.zone.local(2026, 3, 1, 10))

    travel_to Time.zone.local(2026, 3, 31, 23, 59) do
      render partial: "notifications/export_finisheds/export_finished", locals: { notification: notification }
    end

    assert_select "a[href=?]", message_threads_bulk_export_path(notification.export), 1
    assert_includes rendered, "31. 3. 2026"
  end

  test "offers a new export instead of the download once the export is deleted" do
    notification = export_finished(skipped_pdf_paths: %w[a.pdf], finalized_at: Time.zone.local(2026, 3, 1, 10))

    travel_to Time.zone.local(2026, 4, 1) do
      render partial: "notifications/export_finisheds/export_finished", locals: { notification: notification }
    end

    assert_select "a[href=?]", message_threads_bulk_export_path(notification.export), 0
    assert_includes rendered, "zmazaný"
    assert_select "form[action=?]", message_threads_bulk_export_copy_path(notification.export), 1
  end

  test "goes by the creation of exports made before their finish was recorded" do
    notification = export_finished(created_at: 31.days.ago, finalized_at: nil)

    render partial: "notifications/export_finisheds/export_finished", locals: { notification: notification }

    assert_includes rendered, "zmazaný"
  end

  private

  def export_finished(skipped_pdf_paths: [], settings: {}, **attributes)
    export = Export.create!(user: users(:accountants_basic), skipped_pdf_paths: skipped_pdf_paths, settings: settings, **attributes)
    Notifications::ExportFinished.new(user: export.user, export: export)
  end
end
