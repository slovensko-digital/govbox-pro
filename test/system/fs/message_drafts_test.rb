require "application_system_test_case"

class Fs::MessageDraftsTest < ApplicationSystemTestCase
  setup do
    sign_in_as(:accountants_basic)
  end

  test "user can upload a message draft" do
    visit message_threads_path

    click_button "Vytvoriť novú správu"
    click_link "Vytvoriť novú správu na finančnú správu"

    fs_api = Minitest::Mock.new
    fs_api.expect :parse_form, {
      "subject" => "1122334455",
      "form_identifier" => "3055_781"
    },
    [file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml").read]

    FsEnvironment.fs_client.stub :api, fs_api do
      attach_file "content[]", file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml")
      click_button "Nahrať správy"

      assert_text "Správy boli úspešne nahraté"

      assert_content "Podanie pre FS (Správa daní) - platné od 1.4.2024"
      assert_content "Rozpracované"

      within_frame(find("iframe")) do
        assert_text "Všeobecné podanie - správa daní"
        assert_text "Daňové identifikačné číslo:\n1122334455"
      end
    end
  end

  test "user can upload multiple message drafts at once" do
    visit message_threads_path

    click_button "Vytvoriť novú správu"
    click_link "Vytvoriť novú správu na finančnú správu"

    fs_api = Minitest::Mock.new
    fs_api.expect :parse_form, {
      "subject" => "1122334455",
      "form_identifier" => "3055_781"
    },
    [file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml").read]
    fs_api.expect :parse_form, {
      "subject" => "1122334455",
      "form_identifier" => "2682_712"
    },
    [file_fixture("fs/dic1122334455_fs2682_712__v2py_2021.xml").read]

    FsEnvironment.fs_client.stub :api, fs_api do
      attach_file "content[]", [
        file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml"),
        file_fixture("fs/dic1122334455_fs2682_712__v2py_2021.xml")
      ]
      click_button "Nahrať správy"

      assert_text "Správy boli úspešne nahraté"

      Searchable::MessageThread.reindex_all

      visit message_threads_path

      message1 = Fs::MessageDraft.second_to_last
      message2 = Fs::MessageDraft.last

      within_thread_in_listing(message1.thread) do
        assert_text "Podanie pre FS (Správa daní) - platné od 1.4.2024"
        assert_text "Od: #{message1.thread.box.name}"

        within_tags do
          assert_text "Rozpracované"
        end
      end

      within_thread_in_listing(message2.thread) do
        assert_text "Vyhlásenie o poukázaní sumy do výšky 2% (3%) zaplatenej dane za zdaňovacie obdobie 2021"
        assert_text "Od: #{message2.thread.box.name}"

        within_tags do
          assert_text "Rozpracované"
        end
      end
    end
  end

  test "upload button shows a spinner and a second click does not upload the files again" do
    visit message_threads_path

    click_button "Vytvoriť novú správu"
    click_link "Vytvoriť novú správu na finančnú správu"

    slow_fs_api = Object.new
    slow_fs_api.define_singleton_method(:parse_form) do |_content|
      sleep 1
      { "subject" => "1122334455", "form_identifier" => "3055_781" }
    end

    FsEnvironment.fs_client.stub :api, slow_fs_api do
      attach_file "content[]", file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml")

      assert_difference -> { Fs::MessageDraft.count }, 1 do
        upload_button = find_button("Nahrať správy")
        upload_button.click
        assert_selector "button[disabled] svg.animate-spin"
        assert_selector "button[disabled]", text: "Nahrávam"
        upload_button.click

        assert_text "Správy boli úspešne nahraté"
        page.server.wait_for_pending_requests
      end
    end
  end

  test "upload button stays disabled after a successful upload until the next page shows" do
    visit message_threads_path

    click_button "Vytvoriť novú správu"
    click_link "Vytvoriť novú správu na finančnú správu"

    assert_button "Nahrať správy"
    execute_script(<<~JS)
      document.addEventListener("turbo:submit-end", (event) => {
        setTimeout(() => { window.submitterDisabledAfterResponse = event.detail.formSubmission.submitter.disabled })
      }, { once: true })
    JS

    fs_api = Minitest::Mock.new
    fs_api.expect :parse_form, { "subject" => "1122334455", "form_identifier" => "3055_781" },
                  [file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml").read]

    FsEnvironment.fs_client.stub :api, fs_api do
      attach_file "content[]", file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml")
      click_button "Nahrať správy"

      assert_text "Správy boli úspešne nahraté"
      assert_equal true, evaluate_script("window.submitterDisabledAfterResponse")
    end
  end

  test "adding files keeps earlier ones and skips a file that is already there" do
    visit message_threads_path

    click_button "Vytvoriť novú správu"
    click_link "Vytvoriť novú správu na finančnú správu"

    attach_file "content[]", file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml")
    attach_file "content[]", file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml")
    execute_script("document.getElementById('content[]').value = ''") # like a real file dialog, ChromeDriver would append
    attach_file "content[]", file_fixture("fs/dic1122334455_fs2682_712__v2py_2021.xml")

    assert_text "Počet nahratých súborov: 2"
    assert_equal 2, evaluate_script("document.getElementById('content[]').files.length")
  end

  test "user can upload a mix of valid and invalid messages" do
    visit message_threads_path

    click_button "Vytvoriť novú správu"
    click_link "Vytvoriť novú správu na finančnú správu"

    fs_api = Minitest::Mock.new
    fs_api.expect :parse_form, {
      "subject" => "1122334455",
      "form_identifier" => "3055_781"
    },
                  [file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml").read]
    fs_api.expect :parse_form, {
      "subject" => "1122334455",
      "form_identifier" => nil
    },
                  [file_fixture("fs/Test_SV_invalid.xml").read]
    fs_api.expect :parse_form, {
      "subject" => "1122334455",
      "form_identifier" => "2682_712"
    },
                  [file_fixture("fs/dic1122334455_fs2682_712__v2py_2021.xml").read]

    FsEnvironment.fs_client.stub :api, fs_api do
      attach_file "content[]", [
        file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml"),
        file_fixture("fs/Test_SV_invalid.xml"),
        file_fixture("fs/dic1122334455_fs2682_712__v2py_2021.xml")
      ]
      click_button "Nahrať správy"
      assert_text "Niektoré zo správ sa nepodarilo nahrať"

      Searchable::MessageThread.reindex_all

      visit message_threads_path

      message = Fs::MessageDraft.second_to_last

      within_thread_in_listing(message.thread) do
        assert_text "Neznámy formulár - Test_SV_invalid.xml"
        assert_text "Od: #{message.thread.box.name}"

        within_tags do
          assert_text "Rozpracované"
          assert_text "Chybné"
        end
      end
    end
  end

  test "user sees a list of filenames where box was not recognized" do
    visit message_threads_path

    click_button "Vytvoriť novú správu"
    click_link "Vytvoriť novú správu na finančnú správu"

    fs_api = Minitest::Mock.new
    fs_api.expect :parse_form, {
      "subject" => nil,
      "form_identifier" => "3055_781"
    },
                  [file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml").read]
    fs_api.expect :parse_form, {
      "subject" => nil,
      "form_identifier" => nil
    },
                  [file_fixture("fs/Test_SV_invalid.xml").read]

    FsEnvironment.fs_client.stub :api, fs_api do
      attach_file "content[]", [
        file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml"),
        file_fixture("fs/Test_SV_invalid.xml")
      ]
      click_button "Nahrať správy"
      assert_text "dic1122334455_fs3055_781__sprava_dani_2023.xml, Test_SV_invalid.xml"
    end
  end

  test "user can upload message draft only if any FS box exists & :fs_api feature is enabled" do
    sign_in_as(:basic)

    tenant = users(:basic).tenant
    tenant.enable_feature(:upvs, force: true)

    visit message_threads_path

    click_button "Vytvoriť novú správu"
    assert_no_link "Vytvoriť novú správu na finančnú správu"
  end

  test "user can upload a message draft only to the tenant's boxes" do
    sign_in_as(:solver_other)

    visit message_threads_path

    click_button "Vytvoriť novú správu"
    click_link "Vytvoriť novú správu na finančnú správu"

    fs_api = Minitest::Mock.new
    fs_api.expect :parse_form, {
      "subject" => "1122334455",
      "form_identifier" => "3055_781"
    },
    [file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml").read]

    FsEnvironment.fs_client.stub :api, fs_api do
      attach_file "content[]", file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml")
      click_button "Nahrať správy"

      assert_text "Chyba pri spracovaní"
    end
  end

  test "user can upload message draft only if tenant messages limit not exceeded" do
    tenant = users(:solver_other).tenant
    tenant.update(outbox_messages_limit: tenant.messages.outbox.count)

    sign_in_as(:solver_other)

    visit message_threads_path

    click_button "Vytvoriť novú správu"
    click_link "Vytvoriť novú správu na finančnú správu"
    fs_api = Minitest::Mock.new
    fs_api.expect :parse_form, {
      "subject" => "1122334455",
      "form_identifier" => "3055_781"
    },
    [file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml").read]

    attach_file "content[]", file_fixture("fs/dic1122334455_fs3055_781__sprava_dani_2023.xml")
    click_button "Nahrať správy"

    assert_text "Správy nie je možné nahrať. Môžete nahrať iba #{tenant.remaining_outbox_messages_count} správ, kým nedosiahnete limit"
  end

  test "shows detailed error message when submit failed with signer error" do
    message_draft = messages(:fs_accountants_draft_uzmujv14_with_attachment)
    message_draft.update!(
      metadata: message_draft.metadata.merge({
                                               "status" => "submit_fail",
                                               "submit_error_message" => "Podpisujúci nemá oprávnenie na odoslanie správy."
                                             })
    )

    visit message_thread_path(message_draft.thread)

    within_message_in_thread(message_draft) do
      assert_text "Správu sa nepodarilo odoslať"
      assert_text "Chyba pri odoslaní"
      assert_text "Podpisujúci nemá oprávnenie na odoslanie správy."
    end
  end

  test "shows detailed error message when submit failed with multiple signatures error" do
    message_draft = messages(:fs_accountants_draft_uzmujv14_with_attachment)
    message_draft.update!(
      metadata: message_draft.metadata.merge({
                                               "status" => "submit_fail",
                                               "submit_error_message" => "Správa má viacero podpisov. Nie je možné vybrať API prepojenie."
                                             })
    )

    visit message_thread_path(message_draft.thread)

    within_message_in_thread(message_draft) do
      assert_text "Správu sa nepodarilo odoslať"
      assert_text "Chyba pri odoslaní"
      assert_text "Správa má viacero podpisov. Nie je možné vybrať API prepojenie."
    end
  end

  test "shows only basic error when submit failed without error message" do
    message_draft = messages(:fs_accountants_draft_uzmujv14_with_attachment)
    message_draft.update!(
      metadata: message_draft.metadata.merge({
                                               "status" => "submit_fail",
                                               "submit_error_message" => nil
                                             })
    )

    visit message_thread_path(message_draft.thread)

    within_message_in_thread(message_draft) do
      assert_text "Správu sa nepodarilo odoslať"
      assert_no_text "Chyba pri odoslaní"
    end
  end
end
