# frozen_string_literal: true

require_relative "../test_helper"

class OpenAICodexAuthTest < OpenAICodexTestCase
  FakeLoginSession = Struct.new(:opened_url, :wait_timeout) do
    def open_browser
      self.opened_url = "https://example.com/oauth"
    end

    def wait_for_callback(timeout:)
      self.wait_timeout = timeout
      :credential
    end
  end

  def setup
    @auth = RubyLLM::Providers::OpenAICodex::Auth.new(RubyLLM::Configuration.new)
  end

  def test_parse_authorization_input_parses_supported_forms
    assert_equal({code: "auth-code"}, @auth.parse_authorization_input("auth-code"))
    assert_equal(
      {code: "auth-code", state: "state-123"},
      @auth.parse_authorization_input("auth-code#state-123")
    )
    assert_equal(
      {code: "auth-code", state: "state-123"},
      @auth.parse_authorization_input("code=auth-code&state=state-123")
    )
    assert_equal(
      {code: "auth-code", state: "state-123"},
      @auth.parse_authorization_input("https://example.com/callback?code=auth-code&state=state-123")
    )
  end

  def test_build_authorization_url_includes_codex_and_pi_params
    url = @auth.build_authorization_url(
      challenge: "challenge-123",
      state: "state-123",
      originator: "ruby_llm"
    )

    params = URI.parse(url).query.split("&").map { |pair| pair.split("=", 2) }.to_h

    assert_equal "code", params["response_type"]
    assert_equal "challenge-123", params["code_challenge"]
    assert_equal "S256", params["code_challenge_method"]
    assert_equal "state-123", params["state"]
    assert_equal "true", params["id_token_add_organizations"]
    assert_equal "true", params["codex_cli_simplified_flow"]
    assert_equal "ruby_llm", params["originator"]
  end

  def test_start_login_returns_programmatic_session_with_authorization_url
    session = @auth.start_login(originator: "ruby_llm")

    assert_kind_of RubyLLM::Providers::OpenAICodex::Auth::LoginSession, session
    assert_includes session.authorization_url, "response_type=code"
    assert_includes session.authorization_url, "originator=ruby_llm"
    refute_empty session.state
  end

  def test_login_uses_localhost_callback_flow
    session = FakeLoginSession.new

    @auth.stub(:start_login, session) do
      assert_equal :credential, @auth.login(timeout: 30)
    end

    assert_equal "https://example.com/oauth", session.opened_url
    assert_equal 30, session.wait_timeout
  end

  def test_login_with_callback_is_an_explicit_alias_for_localhost_callback_flow
    session = FakeLoginSession.new

    @auth.stub(:start_login, session) do
      assert_equal :credential, @auth.login_with_callback(timeout: 15)
    end

    assert_equal "https://example.com/oauth", session.opened_url
    assert_equal 15, session.wait_timeout
  end
end
