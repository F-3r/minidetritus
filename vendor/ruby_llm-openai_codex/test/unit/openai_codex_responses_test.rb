# frozen_string_literal: true

require_relative "../test_helper"

class OpenAICodexResponsesTest < OpenAICodexTestCase
  class EchoTool < RubyLLM::Tool
    description "Echo input"
    param :text, required: true, desc: "Text to echo"

    def execute(text: nil)
      text
    end
  end

  def setup
    @model = RubyLLM::Model::Info.default("gpt-5-nano", "openai_codex")
  end

  def test_build_request_body_with_instructions_and_input_items
    messages = [
      RubyLLM::Message.new(role: :system, content: "Be concise"),
      RubyLLM::Message.new(role: :user, content: "hello")
    ]

    body = RubyLLM::Providers::OpenAICodex::Responses.build_request_body(
      messages,
      tools: {},
      temperature: nil,
      model: @model,
      stream: false,
      schema: nil,
      thinking: nil,
      tool_prefs: nil
    )

    assert_equal "gpt-5-nano", body[:model]
    assert_equal "Be concise", body[:instructions]
    assert_equal(
      [
        {
          role: "user",
          content: [{type: "input_text", text: "hello"}]
        }
      ],
      body[:input]
    )
    assert_equal false, body[:store]
    assert_equal false, body[:stream]
    assert_equal "auto", body[:tool_choice]
  end

  def test_build_request_body_adds_default_instructions
    body = RubyLLM::Providers::OpenAICodex::Responses.build_request_body(
      [RubyLLM::Message.new(role: :user, content: "hello")],
      tools: {},
      temperature: nil,
      model: @model,
      stream: true,
      schema: nil,
      thinking: nil,
      tool_prefs: nil
    )

    assert_equal "You are a helpful assistant.", body[:instructions]
  end

  def test_build_request_body_formats_tools_for_codex
    body = RubyLLM::Providers::OpenAICodex::Responses.build_request_body(
      [RubyLLM::Message.new(role: :user, content: "hello")],
      tools: {"echo_tool" => EchoTool.new},
      temperature: nil,
      model: @model,
      stream: true,
      schema: nil,
      thinking: nil,
      tool_prefs: {choice: :required, calls: :many}
    )

    assert_equal 1, body[:tools].size
    assert_equal "function", body[:tools][0][:type]
    assert_match(/echo/, body[:tools][0][:name])
    assert_equal "Echo input", body[:tools][0][:description]
    assert_equal true, body[:tools][0][:strict]
    assert_equal(
      {
        "type" => "object",
        "properties" => {
          "text" => {
            "type" => "string",
            "description" => "Text to echo"
          }
        },
        "required" => ["text"],
        "additionalProperties" => false
      },
      body[:tools][0][:parameters]
    )
    assert_equal :required, body[:tool_choice]
    assert_equal true, body[:parallel_tool_calls]
  end

  def test_output_item_done_uses_final_arguments_object_for_tool_calls
    state = RubyLLM::Providers::OpenAICodex::Responses::StreamState.new(model: @model)

    RubyLLM::Providers::OpenAICodex::Responses.handle_stream_event(
      {
        "type" => "response.output_item.added",
        "item" => {
          "type" => "function_call",
          "call_id" => "call_123",
          "id" => "fc_123",
          "name" => "bash"
        }
      },
      state
    )

    RubyLLM::Providers::OpenAICodex::Responses.handle_stream_event(
      {
        "type" => "response.output_item.done",
        "item" => {
          "type" => "function_call",
          "call_id" => "call_123",
          "id" => "fc_123",
          "name" => "bash",
          "arguments" => {"command" => "pwd"}
        }
      },
      state
    )

    tool_call = state.tool_calls["call_123|fc_123"]
    refute_nil tool_call
    assert_equal "bash", tool_call.name
    assert_equal({"command" => "pwd"}, tool_call.arguments)
  end
end
