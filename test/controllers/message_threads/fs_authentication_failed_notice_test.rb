require "test_helper"

class MessageThreads::FsAuthenticationFailedNoticeTest < ActionController::TestCase
  tests MessageThreadsController

  setup do
    @tenant = tenants(:accountants)
    @api_connection = api_connections(:fs_api_connection1)
    @api_connection.update!(custom_name: "FS test prepojenie")
    Current.tenant = @tenant
  end

  teardown do
    Current.reset
  end

  test "admin is asked to check the FS credentials" do
    sign_in_as(users(:accountants_basic))
    @api_connection.mark_authentication_failed!

    get :index

    assert_response :success
    assert_includes @response.body, "Prihlásenie na finančnú správu zlyhalo"
    assert_includes @response.body, "Skontrolujte prihlasovacie údaje pre"
    assert_includes @response.body, edit_admin_tenant_api_connections_fs_api_connection_path(@tenant, @api_connection)
  end

  test "other users are asked to contact their admin" do
    sign_in_as(users(:accountants_user2))
    @api_connection.mark_authentication_failed!

    get :index

    assert_response :success
    assert_includes @response.body, "Prihlásenie na finančnú správu zlyhalo"
    assert_includes @response.body, "Kontaktujte administrátora, aby skontroloval prihlasovacie údaje pre"
    assert_not_includes @response.body, edit_admin_tenant_api_connections_fs_api_connection_path(@tenant, @api_connection)
  end

  private

  def sign_in_as(user)
    Current.user = user
    session[:tenant_id] = @tenant.id
    session[:user_id] = user.id
    session[:login_expires_at] = Time.current + 1.day
  end
end
