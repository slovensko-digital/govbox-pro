require "application_system_test_case"

class MessageDraftsSigningTest < ApplicationSystemTestCase
  test "user can request a signature from a user on message drafts" do
    @thread_general = message_threads(:ssd_main_general)
    # This draft has a form and an attachment, so document selection is shown.
    # Drafts with a single signable object intentionally skip straight to signers.
    @draft = messages(:ssd_main_general_draft_one)

    GroupMembership.create!(user: users(:basic), group: groups(:ssd_signers))

    sign_in_as(:basic)

    visit message_thread_path(@thread_general)

    within_message_in_thread(@draft) do
      # Visualization frames resize after loading; keyboard activation avoids
      # a pointer click landing elsewhere while the draft moves on screen.
      find_button("option-menu-button").send_keys(:enter)
      assert_link "Vyžiadať podpis"
      click_link "Vyžiadať podpis"
    end

    assert_selector "h3#modal-title", text: "Dokumenty na podpis"
    uncheck "Hlavný dokument"
    click_button "Vybrať podpisujúcich"

    assert_selector "h3#modal-title", text: "Podpisujúci"
    click_button "Späť na výber dokumentov"
    assert_selector "h3#modal-title", text: "Dokumenty na podpis"
    click_button "Vybrať podpisujúcich"

    assert_selector "h3#modal-title", text: "Podpisujúci"
    check "Basic user"
    click_button "Uložiť zmeny"

    assert_text "štítky boli upravené"

    assert_text "Na podpis"
    assert_text "Na podpis: Basic user"
  end

  test "user cannot request a signature on an invalid message draft" do
    @thread = message_threads(:ssd_main_empty_draft)
    @draft = messages(:ssd_main_empty_draft)

    sign_in_as(:basic)

    visit message_thread_path(@thread)

    within_message_in_thread(@draft) do
      click_link "Vyžiadať podpis"
    end

    # Wait until the modal frame request finishes, then make sure no signing modal was opened.
    assert_selector "turbo-frame#modal[src]:not([busy])", visible: :all
    assert_no_selector "h3#modal-title", text: "Dokumenty na podpis"
    assert_no_selector "h3#modal-title", text: "Podpisujúci"
  end

  test "user can only sign Fs::MessageDraft form object" do
    @thread = message_threads(:fs_accountants_draft_uzmujv14_with_attachment)
    @message = @thread.messages.find { |message| message.draft? }

    GroupMembership.create!(user: users(:accountants_basic), group: groups(:accountants_signers))

    sign_in_as(:accountants_basic)

    visit message_thread_path(@thread)

    within_message_in_thread(@message) do
      click_link "Podpísať"
    end

    assert_text "Prebieha podpisovanie"
    assert_text "Spúšťa sa aplikácia Autogram..."

    page.go_back
  end

  test "user can not sign Fs::MessageDraft if the only api connection of the box is owned by another user" do
    @thread = message_threads(:fs_accountants_draft_uzmujv14_with_attachment)
    @message = @thread.messages.find { |message| message.draft? }

    GroupMembership.create!(user: users(:accountants_basic), group: groups(:accountants_signers))
    api_connections(:fs_api_connection1).update!(owner: users(:accountants_user2))

    sign_in_as(:accountants_basic)

    visit message_thread_path(@thread)

    within_message_in_thread(@message) do
      assert_link "Vyžiadať podpis"
      assert_no_link "Podpísať"
    end
  end
end
