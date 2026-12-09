require "application_system_test_case"

class FsAuthenticationFailedStickyNoteTest < ApplicationSystemTestCase
  setup do
    @api_connection = api_connections(:fs_api_connection1)
    @api_connection.update!(custom_name: "FS test prepojenie")
  end

  test "admin sees sticky note after fs authentication failure" do
    sign_in_as(:accountants_basic)
    visit message_threads_path
    save_screenshot "tmp/fs-auth-sticky-01-before-failure.png"

    first_box = @api_connection.boxes.where(type: "Fs::Box").active.syncable.merge(Fs::Box.with_sent_messages).order(:id).first
    expected_api_connection = @api_connection
    fs_client = Class.new do
      define_method(:api) do |api_connection:, box:|
        raise "unexpected api connection" unless api_connection == expected_api_connection
        raise "unexpected box" unless box == first_box

        Class.new do
          def fetch_received_messages(**)
            raise Fs::AuthenticationError, "bad credentials"
          end
        end.new
      end
    end.new

    FsEnvironment.stub :fs_client, fs_client do
      Fs::SyncApiConnectionJob.perform_now(@api_connection)
    end

    visit message_threads_path
    assert_text "Prihlásenie na finančnú správu zlyhalo"
    assert_text "FS test prepojenie"
    save_screenshot "tmp/fs-auth-sticky-02-after-failure.png"

    click_on "FS test prepojenie"
    assert_text "Úprava prepojenia s FS"
    save_screenshot "tmp/fs-auth-sticky-03-edit-connection-modal.png"
  end

  test "other users see sticky note asking them to contact their admin" do
    sign_in_as(:accountants_user2)
    @api_connection.mark_authentication_failed!

    visit message_threads_path
    assert_text "Prihlásenie na finančnú správu zlyhalo"
    assert_text "Kontaktujte administrátora, aby skontroloval prihlasovacie údaje pre FS test prepojenie."
    assert_no_link "FS test prepojenie"
    save_screenshot "tmp/fs-auth-sticky-04-other-user.png"
  end

  test "sticky note disappears after admin saves working credentials" do
    sign_in_as(:accountants_basic)
    @api_connection.mark_authentication_failed!

    visit message_threads_path
    click_on "FS test prepojenie"
    fill_in "Heslo na portál FS", with: "new-password"
    save_screenshot "tmp/fs-auth-sticky-05-new-password.png"

    subjects = @api_connection.boxes.map do |box|
      { "name" => box.name.delete_prefix("FS "), "dic" => box.settings_dic, "subject_id" => box.settings_subject_id }
    end
    FsEnvironment.fs_client.stub :api, Struct.new(:get_subjects).new(subjects) do
      click_on "Uložiť"
      assert_text "API prepojenie bolo úspešne upravené"
    end
    save_screenshot "tmp/fs-auth-sticky-06-saved.png"

    visit message_threads_path
    assert_no_text "Prihlásenie na finančnú správu zlyhalo"
    save_screenshot "tmp/fs-auth-sticky-07-after-fix.png"
  end

  test "admin sees alert when FS rejects the new credentials" do
    sign_in_as(:accountants_basic)
    @api_connection.mark_authentication_failed!

    visit message_threads_path
    click_on "FS test prepojenie"
    fill_in "Heslo na portál FS", with: "wrong-password"

    FsEnvironment.fs_client.stub :api, ->(*) { raise Fs::AuthenticationError, "Bad FS credentials" } do
      click_on "Uložiť"
      assert_text "Prepojenie bolo uložené, ale prihlásenie na finančnú správu sa nepodarilo"
    end
    save_screenshot "tmp/fs-auth-sticky-08-rejected-password.png"
  end
end
