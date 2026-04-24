# frozen_string_literal: true

require_relative "../test_helper"

class BestLanguageToLearn < RubyLLM::Tool
  description "Gets the best language to learn"

  def execute
    "Ruby"
  end
end

class OpenAICodexResponsesIntegrationTest < OpenAICodexIntegrationTestCase
  def test_replays_current_codex_tool_calling_rejection
    use_cassette("openai_codex_tool_call") do
      configure_request_credentials!("openai_codex_tool_call", auth_file:)

      chat = build_chat(model: model)
        .with_tool(BestLanguageToLearn, choice: :required)

      error = assert_raises(RubyLLM::BadRequestError) do
        chat.ask("Use the available tool, then answer with exactly one sentence.")
      end

      assert_equal 400, error.response.status
      assert_includes error.response.request_body.to_s, "\"tools\":[{\"type\":\"function\",\"function\":"
    end
  end

  def test_replays_current_structured_output_rejection
    use_cassette("openai_codex_structured_output") do
      configure_request_credentials!("openai_codex_structured_output", auth_file:)

      error = assert_raises(RubyLLM::BadRequestError) do
        build_chat(model: model)
          .with_schema(
            {
              name: "person_response",
              schema: {
                type: "object",
                properties: {
                  name: {type: "string"},
                  age: {type: "integer"}
                },
                required: %w[name age],
                additionalProperties: false
              }
            }
          )
          .ask("Generate a person named Alice who is 28 years old.")
      end

      assert_equal 400, error.response.status
      assert_includes error.response.request_body.to_s, "\"response_format\":"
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
