require "test_helper"

class SiteAdminTenantsFsOnboardingsTest < ActionDispatch::IntegrationTest
  test "creates onboarding" do
    onboarding_params = {
      tenant_name: "Test tenant",
      ico: "09173804",
      admin_user_name: "Test admin",
      saml_identifier: "test-saml-identifier",
      tenant_contact_email: "admin@test.sk",
      trial: true
    }

    fs_api = Minitest::Mock.new
    fs_api.expect :create_user, {
      "id" => 1
    },
    **{crm_identifier: "TRIAL GO - #{onboarding_params[:tenant_name]}", api_token_public_key: String}

    FsEnvironment.fs_client.stub :admin_api, fs_api do
      post "/api/site_admin/tenants/fs/onboardings",
           params: { onboarding: onboarding_params, token: generate_api_token },
           as: :json
    end

    assert_response :ok
    json_response = JSON.parse(response.body)
    assert json_response["id"].present?
    assert_equal %w[fs_api fs_sync fs_html_visualization], Tenant.find(json_response["id"]).feature_flags
  end

  test "returns unauthorized for invalid token" do
    invalid_key_pair = OpenSSL::PKey::RSA.new(2048)

    Fs::OnboardingService.stub(:new, ->(_) { flunk "service should not be called for unauthorized requests" }) do
      post "/api/site_admin/tenants/fs/onboardings",
           params: {
             onboarding: {
               tenant_name: "Test tenant",
               admin_user_name: "Test admin",
               saml_identifier: "test-saml-identifier"
             },
             token: generate_api_token(key_pair: invalid_key_pair)
           },
           as: :json
    end

    assert_response :unauthorized
    json_response = JSON.parse(response.body)
    assert_match "Unauthorized", json_response["message"]
  end

  test "returns bad request when onboarding params are missing" do
    post "/api/site_admin/tenants/fs/onboardings",
         params: { token: generate_api_token },
         as: :json

    assert_response :bad_request

    json_response = JSON.parse(response.body)
    assert_match "can't be blank", json_response["message"]
  end

  test "returns conflict when creating the same tenant with same user twice" do
    onboarding_params = {
      tenant_name: "Duplicate tenant",
      ico: "87654321",
      admin_user_name: "Admin",
      saml_identifier: "admin-dup@example.com",
      tenant_contact_email: "admin-dup@example.com",
      trial: true
    }

    fs_api = Minitest::Mock.new
    fs_api.expect :create_user, {
      "id" => 1
    },
    **{crm_identifier: "TRIAL GO - #{onboarding_params[:tenant_name]}", api_token_public_key: String}

    FsEnvironment.fs_client.stub :admin_api, fs_api do
      post "/api/site_admin/tenants/fs/onboardings",
           params: { onboarding: onboarding_params, token: generate_api_token },
           as: :json
    end

    assert_response :ok

    post "/api/site_admin/tenants/fs/onboardings",
         params: { onboarding: onboarding_params, token: generate_api_token },
         as: :json

    assert_response :conflict
    json_response = JSON.parse(response.body)
    assert_match "Tenant already exists", json_response["message"]
  end

  test "returns conflict when creating the same tenant with different user twice" do
    onboarding_params = {
      tenant_name: "Duplicate tenant",
      ico: "87654321",
      admin_user_name: "Admin",
      saml_identifier: "admin-dup@example.com",
      tenant_contact_email: "admin-dup@example.com",
      trial: true
    }

    fs_api = Minitest::Mock.new
    fs_api.expect :create_user, {
      "id" => 1
    },
    **{crm_identifier: "TRIAL GO - #{onboarding_params[:tenant_name]}", api_token_public_key: String}

    FsEnvironment.fs_client.stub :admin_api, fs_api do
      post "/api/site_admin/tenants/fs/onboardings",
           params: { onboarding: onboarding_params, token: generate_api_token },
           as: :json
    end

    assert_response :ok

    post "/api/site_admin/tenants/fs/onboardings",
         params: { onboarding: onboarding_params.merge!({
                                                          admin_user_name: "Another Admin",
                                                          saml_identifier: "admin-dup2@example.com"
                                                        }
         ), token: generate_api_token },
         as: :json

    assert_response :conflict
    json_response = JSON.parse(response.body)
    assert_match "Tenant already exists", json_response["message"]
  end
end
