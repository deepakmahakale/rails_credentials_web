require "test_helper"

class RequestsControllerTest < ActionDispatch::IntegrationTest
  SHARED = "stripe:\n  key: sk_live_OLD\nmailgun: mg_OLD\n"
  CR = RailsCredentialsWeb::ChangeRequest

  setup { write_credentials(SHARED) }

  def as(name) = RailsCredentialsWeb.config.current_user = ->(_) { name }
  def last_request = CR.all("default").first

  def propose_update(value = "sk_live_NEW", reason: "Rotate after offboarding")
    patch "/credentials/default", params: { propose: "1", reason: reason, secret: { key: "stripe.key", type: "string", value: value, note: "" } }
  end

  # --- proposing ---------------------------------------------------------------------------

  test "Propose change saves a request instead of the credentials, and opens it" do
    as "Priya"
    propose_update
    request = last_request
    assert_redirected_to "/credentials/default/requests/#{request.id}"
    assert_equal SHARED, read_credentials
    assert_equal ["Rotate after offboarding", "Priya"], [request.title, request.by]
    follow_redirect!
    assert_select ".cs-flash", text: /Commit config\/credentials_requests\/.*\.yml and open a pull request/
  end

  test "an invalid proposal shows the form error and saves nothing" do
    post "/credentials/default", params: { propose: "1", secret: { key: "stripe.key", type: "string", value: "x" } }
    assert_response :unprocessable_entity
    assert_select ".cs-form-error", text: /already exists/
    assert_equal [], CR.all
  end

  test "files that require approval turn every save and delete into a proposal, even crafted ones" do
    RailsCredentialsWeb.config.require_approval_for = %w[default]
    get "/credentials"
    assert_select "#cs-add-submit", 0
    assert_select "button[name=propose]", text: "Propose change"
    assert_select ".cs-approval-hint", text: /need approval/
    assert_select %(form.cs-delete[data-confirm^="Propose deleting"])

    post "/credentials/default", params: { secret: { key: "new.key", type: "string", value: "v" } } # no propose param
    patch "/credentials/default", params: { secret: { key: "stripe.key", type: "string", value: "sk_live_NEW", note: "" } }
    delete "/credentials/default", params: { key: "mailgun" }
    assert_equal SHARED, read_credentials
    assert_equal %w[add delete update], CR.all("default").map { |r| r.changes.first["op"] }.sort
  end

  # --- reviewing -------------------------------------------------------------------------------

  test "the requests list and the pending count" do
    as "Priya"
    propose_update
    get "/credentials/default/requests"
    assert_select ".cs-subnav-link .cs-count-pill", text: "1"
    assert_select ".cs-request-row .cs-status--pending"
    assert_select ".cs-request-row .cs-request-title", text: "Rotate after offboarding"
    assert_select ".cs-request-row .cs-op--update", text: /stripe.key/
  end

  test "the review page masks values and reveals them one at a time" do
    as "Priya"
    propose_update
    get "/credentials/default/requests/#{last_request.id}"
    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    refute_includes response.body, "sk_live_NEW"
    refute_includes response.body, "sk_live_OLD"
    assert_select "[data-reveal-url='/credentials/default/reveal?key=stripe.key']"

    get "/credentials/default/requests/#{last_request.id}/reveal", params: { key: "stripe.key" }
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_equal({ "key" => "stripe.key", "value" => "sk_live_NEW" }, response.parsed_body)
    get "/credentials/default/requests/#{last_request.id}/reveal", params: { key: "mailgun" }
    assert_response :not_found
  end

  test "someone else approves and it's applied, with CSRF on" do
    as "Priya"
    propose_update
    id = last_request.id
    as "Marcus"
    with_forgery_protection do
      get "/credentials/default/requests/#{id}"
      token = css_select("form.cs-review-approve input[name=authenticity_token]").first["value"]
      post "/credentials/default/requests/#{id}/approve", params: { authenticity_token: token }
    end
    assert_redirected_to "/credentials/default"
    follow_redirect!
    assert_select ".cs-flash", text: /Applied “Rotate after offboarding”. Commit config\/credentials.yml.enc/
    assert_equal "sk_live_NEW", YAML.load(read_credentials).dig("stripe", "key")
    assert_equal "applied", CR.find(id).status
  end

  test "the proposer can't approve their own request, only withdraw it" do
    as "Priya"
    propose_update
    id = last_request.id
    get "/credentials/default/requests/#{id}"
    assert_select "form.cs-review-approve button[disabled]"
    assert_select "form.cs-review-reject button", text: "Withdraw"

    post "/credentials/default/requests/#{id}/approve"
    follow_redirect!
    assert_select ".cs-flash--alert", text: /someone else has to approve/
    assert_equal SHARED, read_credentials
  end

  test "an out-of-date request warns and needs the checkbox" do
    as "Priya"
    propose_update
    id = last_request.id
    environment.update("stripe.key", "sk_live_SOMEONE_ELSE")
    as "Marcus"
    get "/credentials/default/requests/#{id}"
    assert_select ".cs-flash--alert", text: /changed since this was proposed/
    assert_select "input[name=apply_anyway]"

    post "/credentials/default/requests/#{id}/approve"
    assert_equal "sk_live_SOMEONE_ELSE", YAML.load(read_credentials).dig("stripe", "key"), "not applied without the checkbox"
    post "/credentials/default/requests/#{id}/approve", params: { apply_anyway: "1" }
    assert_equal "sk_live_NEW", YAML.load(read_credentials).dig("stripe", "key")
  end

  test "rejecting keeps the credentials and records the reason" do
    as "Priya"
    propose_update
    id = last_request.id
    as "Marcus"
    post "/credentials/default/requests/#{id}/reject", params: { note: "Wrong key" }
    assert_redirected_to "/credentials/default/requests"
    assert_equal SHARED, read_credentials
    get "/credentials/default/requests/#{id}"
    assert_select ".cs-request-meta", text: /Rejected by Marcus.*Wrong key/m
    assert_select "form.cs-review-approve", 0
  end

  test "the activity log tells the whole story" do
    as "Priya"
    propose_update
    id = last_request.id
    as "Marcus"
    post "/credentials/default/requests/#{id}/approve"
    get "/credentials/default/activity"
    texts = css_select(".cs-log-text").map { |n| n.text.squish }
    assert_equal ["Marcus approved Priya’s request Rotate after offboarding",
                  "Priya changed the value of stripe.key approved by Marcus",
                  "Priya proposed changing stripe.key Rotate after offboarding"], texts
  end

  test "unknown requests and requests for another file are not found" do
    as "Priya"
    propose_update
    write_credentials("a: 1\n", "production")
    get "/credentials/default/requests/nope"
    assert_response :not_found
    get "/credentials/production/requests/#{last_request.id}"
    assert_response :not_found
  end

  test "titles are escaped" do
    as "Priya"
    propose_update(reason: "<script>alert(1)</script>")
    get "/credentials/default/requests"
    refute_includes response.body, "<script>alert(1)</script>"
  end

  def with_forgery_protection
    previous = [ActionController::Base.allow_forgery_protection, ActionController::Base.per_form_csrf_tokens]
    ActionController::Base.allow_forgery_protection = true
    ActionController::Base.per_form_csrf_tokens = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection, ActionController::Base.per_form_csrf_tokens = previous
  end
end
