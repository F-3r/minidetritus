# frozen_string_literal: true

require "bundler/setup"
require "json"
require "minitest/autorun"
require "ruby_llm/openai_codex"
require "vcr"
require "webmock/minitest"

Dir[File.expand_path("support/**/*.rb", __dir__)].sort.each { |path| require path }

VCR.configure do |config|
  config.cassette_library_dir = "spec/fixtures/vcr_cassettes"
  config.hook_into :webmock
  config.default_cassette_options = {
    record: ENV["CI"] ? :none : :once
  }
  config.allow_http_connections_when_no_cassette = true

  config.filter_sensitive_data("<OPENAI_CODEX_AUTH_FILE>") { ENV.fetch("OPENAI_CODEX_AUTH_FILE", nil) }
  config.filter_sensitive_data("<OPENAI_CODEX_AUTH_RESPONSE>") { ENV.fetch("OPENAI_CODEX_AUTH_RESPONSE", nil) }
  config.filter_sensitive_data("<OPENAI_CODEX_ACCESS_TOKEN>") { ENV.fetch("OPENAI_CODEX_ACCESS_TOKEN", nil) }
  config.filter_sensitive_data("<OPENAI_CODEX_REFRESH_TOKEN>") { ENV.fetch("OPENAI_CODEX_REFRESH_TOKEN", nil) }
  config.filter_sensitive_data("Bearer <AUTH_TOKEN>") do |interaction|
    interaction.request.headers["Authorization"]&.first
  end

  config.filter_sensitive_data(OpenAICodexVcrHelpers::FIXTURE_ACCOUNT_ID) do |interaction|
    interaction.request.headers["chatgpt-account-id"]&.first
  end

  config.filter_sensitive_data("<COOKIE>") do |interaction|
    interaction.response.headers["Set-Cookie"]&.first
  end

  config.before_record do |interaction|
    if interaction.request.headers["Authorization"]
      interaction.request.headers["Authorization"] = ["Bearer <AUTH_TOKEN>"]
    end

    if interaction.request.headers["chatgpt-account-id"]
      interaction.request.headers["chatgpt-account-id"] = [OpenAICodexVcrHelpers::FIXTURE_ACCOUNT_ID]
    end

    if interaction.response.headers["Set-Cookie"]
      interaction.response.headers["Set-Cookie"] = ["<COOKIE>"]
    end

    OpenAICodexVcrHelpers.normalize_oauth_token_response!(interaction) if OpenAICodexVcrHelpers.oauth_token_response?(
      interaction
    )
  end

  config.before_playback do |interaction|
    OpenAICodexVcrHelpers.normalize_oauth_token_response!(interaction) if OpenAICodexVcrHelpers.oauth_token_response?(
      interaction
    )
  end
end

module OpenAICodexTestVcr
  def use_cassette(name, &block)
    VCR.use_cassette(name, &block)
  end
end

class OpenAICodexTestCase < Minitest::Test
  def teardown
    RubyLLM.configure do |config|
      config.request_timeout = nil
      config.max_retries = nil
      config.openai_codex_auth_file = nil
      config.openai_codex_access_token = nil
      config.openai_codex_refresh_token = nil
      config.openai_codex_account_id = nil
      config.openai_codex_expires_at = nil
    end
  end
end

class OpenAICodexIntegrationTestCase < OpenAICodexTestCase
  include OpenAICodexTestVcr
  include OpenAICodexVcrHelpers
end
