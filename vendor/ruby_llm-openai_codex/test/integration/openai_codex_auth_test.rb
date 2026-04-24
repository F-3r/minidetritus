# frozen_string_literal: true

require_relative "../test_helper"

class OpenAICodexAuthIntegrationTest < OpenAICodexIntegrationTestCase
  def test_replays_recorded_oauth_authorization_code_exchange
    use_cassette("openai_codex_login") do
      recorded_cassette = cassette_recorded?("openai_codex_login")

      credential =
        if recorded_cassette
          RubyLLM::Providers::OpenAICodex::Auth.new(RubyLLM.config).exchange_authorization_code(
            code: "vcr-auth-code",
            verifier: "vcr-code-verifier"
          )
        else
          config = RubyLLM::Configuration.new
          config.request_timeout = 30
          config.max_retries = 0
          config.openai_codex_auth_file = recording_auth_file

          RubyLLM::Providers::OpenAICodex::Auth.new(config).login_with_callback(timeout: 300)
        end

      refute_empty credential.access
      refute_empty credential.refresh
      if recorded_cassette
        assert_equal OpenAICodexVcrHelpers::FIXTURE_ACCOUNT_ID, credential.account_id
      else
        refute_empty credential.account_id
      end
      assert_operator credential.expires, :>, (Time.now.to_f * 1000).to_i
    end
  end

  def test_replays_or_records_real_token_refresh
    use_cassette("openai_codex_refresh") do
      config = RubyLLM::Configuration.new
      config.request_timeout = 30
      config.max_retries = 0
      config.openai_codex_auth_file = recording_auth_file

      if cassette_recorded?("openai_codex_refresh")
        config.openai_codex_access_token = build_jwt(account_id: OpenAICodexVcrHelpers::FIXTURE_ACCOUNT_ID)
        config.openai_codex_refresh_token = OpenAICodexVcrHelpers::FIXTURE_REFRESH_TOKEN
        config.openai_codex_account_id = OpenAICodexVcrHelpers::FIXTURE_ACCOUNT_ID
      else
        unless auth_file_available?(auth_file)
          RubyLLM::Providers::OpenAICodex.login_with_callback(RubyLLM.config, timeout: 300)
        end

        current = RubyLLM::Providers::OpenAICodex.current_credential(RubyLLM.config)
        config.openai_codex_access_token = current.access
        config.openai_codex_refresh_token = current.refresh
        config.openai_codex_account_id = current.account_id
      end
      config.openai_codex_expires_at = 1

      refreshed = RubyLLM::Providers::OpenAICodex.refresh_credential(config)

      refute_empty refreshed.access
      refute_empty refreshed.refresh
      refute_empty refreshed.account_id
      assert_operator refreshed.expires, :>, 1
    end
  end

  private

  def auth_file
    ENV.fetch("OPENAI_CODEX_AUTH_FILE", File.expand_path("~/.ruby_llm/auth.json"))
  end

  def recording_auth_file
    File.expand_path("../support/tmp/openai_codex_vcr_auth.json", __dir__)
  end
end
