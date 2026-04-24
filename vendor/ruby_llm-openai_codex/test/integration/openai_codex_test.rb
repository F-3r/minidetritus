# frozen_string_literal: true

require_relative "../test_helper"

class OpenAICodexIntegrationTest < OpenAICodexIntegrationTestCase
  def test_replays_real_codex_chat_response
    use_cassette("openai_codex_live_chat") do
      configure_request_credentials!("openai_codex_live_chat", auth_file:)

      response = build_chat(model: model).ask("Reply with exactly: codex cassette ok")

      assert_includes response.content.to_s.downcase, "codex"
      assert_includes response.content.to_s.downcase, "ok"
      refute_nil response.model_id
    end
  end

  def test_replays_real_api_failure_for_invalid_model
    use_cassette("openai_codex_invalid_model") do
      configure_request_credentials!("openai_codex_invalid_model", auth_file:)

      error = assert_raises(RubyLLM::Error) do
        build_chat(model: "gpt-5.3-codex-does-not-exist").ask("Hello")
      end

      assert_match(/model|invalid|not found/i, error.message)
    end
  end

  private

  def auth_file
    ENV.fetch("OPENAI_CODEX_AUTH_FILE", File.expand_path("~/.ruby_llm/auth.json"))
  end

  def model
    ENV.fetch("CODEX_MODEL", "gpt-5.3-codex")
  end
end
