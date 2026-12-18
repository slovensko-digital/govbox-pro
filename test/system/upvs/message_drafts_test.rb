require "application_system_test_case"

class Upvs::MessageDraftsTest < ApplicationSystemTestCase
  test "user can create message draft from template only if any UPVS box exists" do
    sign_in_as(:accountants_basic)

    visit message_threads_path

    click_button "Vytvoriť novú správu"
    assert_no_link "Napísať novú správu na slovensko.sk"
  end

  test "user can upload message draft only if tenant messages limit not exceeded" do
    tenant = users(:basic).tenant
    tenant.enable_feature(:upvs, force: true)
    tenant.update(outbox_messages_limit: tenant.messages.outbox.count)

    sign_in_as(:basic)

    visit message_threads_path

    click_button "Vytvoriť novú správu"
    click_link "Napísať novú správu na slovensko.sk"

    click_button "Vytvoriť správu"

    assert_text "Dosiahli ste limit #{tenant.outbox_messages_limit} správ"
  end

  test "create button is disabled and shows a spinner while the form is being submitted" do
    tenant = users(:basic).tenant
    tenant.enable_feature(:upvs, force: true)
    tenant.update(outbox_messages_limit: tenant.messages.outbox.count)

    sign_in_as(:basic)

    visit message_threads_path

    click_button "Vytvoriť novú správu"
    click_link "Napísať novú správu na slovensko.sk"

    assert_button "Vytvoriť správu"
    execute_script("const fetch = window.fetch; window.fetch = (...args) => new Promise((r) => setTimeout(r, 1000)).then(() => fetch(...args))") # slow request

    click_button "Vytvoriť správu"

    assert_selector "button[disabled] svg.animate-spin"
    assert_selector "button[disabled]", text: "Vytváram"

    assert_text "Dosiahli ste limit #{tenant.outbox_messages_limit} správ"
  end

end
