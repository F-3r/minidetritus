# frozen_string_literal: true

require "digest"

module RubyLLM
  module Providers
    class OpenAICodex
      # Codex Responses API transport helpers.
      module Responses
        module_function

        DEFAULT_TEXT_VERBOSITY = "medium"
        DEFAULT_INCLUDE = ["reasoning.encrypted_content"].freeze
        DEFAULT_INSTRUCTIONS = "You are a helpful assistant."

        def complete(connection, messages, tools:, temperature:, model:, params: {}, headers: {}, schema: nil,
          thinking: nil, tool_prefs: nil, &)
          payload = Utils.deep_merge(
            build_request_body(
              messages,
              tools: tools,
              temperature: temperature,
              model: model,
              stream: true,
              schema: schema,
              thinking: thinking,
              tool_prefs: tool_prefs
            ),
            params
          )

          stream_response(connection, payload, headers, model, &)
        end

        def build_request_body(messages, tools:, temperature:, model:, stream:, schema:, thinking:, tool_prefs:)
          instructions, input = convert_messages(messages)
          body = {
            model: model.id,
            store: false,
            stream: stream,
            input: input,
            text: {verbosity: DEFAULT_TEXT_VERBOSITY},
            include: DEFAULT_INCLUDE.dup,
            tool_choice: "auto",
            parallel_tool_calls: true
          }
          body[:instructions] = instructions.to_s.empty? ? DEFAULT_INSTRUCTIONS : instructions
          body[:temperature] = temperature unless temperature.nil?

          if tools.any?
            body[:tools] = tools.map { |_, tool| codex_tool_for(tool) }
            body[:tool_choice] = build_tool_choice(tool_prefs[:choice]) unless tool_prefs&.dig(:choice).nil?
            body[:parallel_tool_calls] = tool_prefs[:calls] == :many unless tool_prefs&.dig(:calls).nil?
          end

          if schema
            body[:response_format] = {
              type: "json_schema",
              json_schema: {
                name: schema[:name],
                schema: schema[:schema],
                strict: schema[:strict]
              }
            }
          end

          if thinking&.respond_to?(:enabled?) ? thinking.enabled? : thinking
            body[:reasoning] = {
              effort: reasoning_effort(thinking),
              summary: reasoning_summary(thinking)
            }.compact
          end

          body
        end

        def codex_tool_for(tool)
          parameters = OpenAI::Tools.parameters_schema_for(tool).dup
          strict = parameters.delete("strict")

          {
            type: "function",
            name: tool.name,
            description: tool.description,
            strict: strict.nil? ? false : strict,
            parameters: parameters
          }
        end

        def build_tool_choice(choice)
          case choice
          when :auto, :none, :required
            choice
          else
            {type: "function", name: choice.to_s}
          end
        end

        def reasoning_effort(thinking)
          return nil unless thinking.respond_to?(:effort)

          thinking.effort
        end

        def reasoning_summary(thinking)
          return nil unless thinking.respond_to?(:summary)

          thinking.summary
        end

        def convert_messages(messages)
          instructions = []
          input = []

          messages.each do |msg|
            case msg.role
            when :system
              text = extract_text(msg.content)
              instructions << text if text && !text.empty?
            when :user
              input << {
                role: "user",
                content: [{type: "input_text", text: extract_text(msg.content)}]
              }
            when :assistant
              assistant_items = assistant_items_for(msg)
              input.concat(assistant_items) if assistant_items.any?
            when :tool
              input << {
                type: "function_call_output",
                call_id: msg.tool_call_id.to_s.split("|").first,
                output: extract_text(msg.content)
              }
            end
          end

          [instructions.join("\n\n"), input]
        end

        def assistant_items_for(msg)
          items = []
          text = extract_text(msg.content)

          if text && !text.empty?
            items << {
              type: "message",
              role: "assistant",
              content: [{type: "output_text", text: text, annotations: []}],
              status: "completed",
              id: text_signature_id(msg)
            }.compact
          end

          if msg.tool_calls&.any?
            items.concat(
              msg.tool_calls.values.map do |tool_call|
                call_id, item_id = tool_call.id.to_s.split("|", 2)
                {
                  type: "function_call",
                  call_id: call_id,
                  id: item_id,
                  name: tool_call.name,
                  arguments: JSON.generate(tool_call.arguments)
                }.compact
              end
            )
          end

          items
        end

        def text_signature_id(msg)
          return nil unless msg.respond_to?(:thinking) && msg.thinking&.signature

          signature = msg.thinking.signature
          return signature if signature.is_a?(String) && signature.length <= 64

          "msg_#{Digest::SHA256.hexdigest(signature.to_s)[0, 16]}"
        end

        def extract_text(content)
          case content
          when nil
            ""
          when String
            content
          when Content
            content.text.to_s
          when Content::Raw
            content.value.to_s
          when Array
            content.filter_map do |part|
              if part.is_a?(Hash) && part["type"] == "text"
                part["text"]
              elsif part.is_a?(Hash) && part[:type] == "text"
                part[:text]
              end
            end.join
          else
            content.to_s
          end
        end

        def stream_response(connection, payload, headers, model, &block)
          parsed = StreamState.new(model:)
          response = connection.post(response_url, payload) do |req|
            req.headers.merge!(headers) unless headers.empty?
            if Faraday::VERSION.start_with?("1")
              req.options[:on_data] = build_on_data_handler(parsed, &block)
            else
              req.options.on_data = build_on_data_handler(parsed, &block)
            end
          end

          parsed.raw_response ||= response.body if response.respond_to?(:body)
          parsed.to_message(response)
        end

        def build_on_data_handler(state, &block)
          parser = EventStreamParser::Parser.new

          proc do |chunk, _bytes = nil, _env = nil|
            parser.feed(chunk) do |type, data|
              next unless data && data != "[DONE]"

              event = JSON.parse(data)
              handle_stream_event(event, state, &block)
            rescue JSON::ParserError
              next
            end
          end
        end

        def handle_stream_event(event, state, &block)
          type = event["type"].to_s
          case type
          when "response.created"
            state.response_id = event.dig("response", "id")
            state.model_id ||= event.dig("response", "model") || state.model_id
          when "response.output_item.added"
            item = event["item"] || {}
            state.current_item = item
            case item["type"]
            when "message"
              state.current_text = +""
            when "function_call"
              state.current_tool_call = {
                id: "#{item["call_id"]}|#{item["id"]}",
                name: item["name"],
                arguments: +""
              }
            end
          when "response.output_text.delta"
            delta = event["delta"].to_s
            state.text << delta
            if block_given?
              block&.call(
                Chunk.new(
                  role: :assistant,
                  model_id: state.model_id,
                  content: delta,
                  tokens: Tokens.build
                )
              )
            end
          when "response.function_call_arguments.delta"
            delta = event["delta"].to_s
            state.current_tool_call[:arguments] << delta if state.current_tool_call
            if block && state.current_tool_call
              block.call(
                Chunk.new(
                  role: :assistant,
                  model_id: state.model_id,
                  content: nil,
                  tool_calls: {
                    state.current_tool_call[:id] => ToolCall.new(
                      id: state.current_tool_call[:id],
                      name: state.current_tool_call[:name],
                      arguments: state.current_tool_call[:arguments]
                    )
                  },
                  tokens: Tokens.build
                )
              )
            end
          when "response.output_item.done"
            item = event["item"] || {}
            if item["type"] == "function_call" && state.current_tool_call
              parsed_arguments = parse_tool_call_arguments(item["arguments"])
              arguments =
                if parsed_arguments.is_a?(Hash)
                  parsed_arguments
                elsif state.current_tool_call[:arguments].is_a?(String) && !state.current_tool_call[:arguments].empty?
                  parse_tool_call_arguments(state.current_tool_call[:arguments])
                else
                  {}
                end
              state.tool_calls[state.current_tool_call[:id]] = ToolCall.new(
                id: state.current_tool_call[:id],
                name: state.current_tool_call[:name],
                arguments: arguments
              )
              state.current_tool_call = nil
            elsif item["type"] == "message"
              state.model_id ||= event.dig("response", "model")
            end
          when "response.completed", "response.done", "response.incomplete"
            response = event["response"] || {}
            state.response_id ||= response["id"]
            state.model_id ||= response["model"]
            state.usage = response["usage"] || {}
            state.status = response["status"].to_s
            state.raw_response = response
          when "response.failed"
            error = event.dig("response", "error", "message") || "Codex response failed"
            raise Error, error
          when "error"
            raise Error, event["message"].to_s.empty? ? "Codex error" : event["message"]
          else
            warn "[openai_codex] unhandled SSE event: #{type} #{event.inspect}" if ENV["CODEX_DEBUG_SSE"] == "1"
          end
        end

        def response_url
          "codex/responses"
        end

        def parse_completion_response(response)
          data = response.body
          return if data.nil? || data.empty?

          if data.is_a?(Hash) && data["output"].is_a?(Array)
            parse_codex_response_object(data, response)
          else
            raise Error.new(response, data.dig("error", "message")) if data.is_a?(Hash) && data.dig("error", "message")

            raise Error.new(response, "Unexpected Codex response format")
          end
        end

        def parse_codex_response_object(data, response)
          content = +""
          tool_calls = {}
          model_id = data["model"]

          Array(data["output"]).each do |item|
            case item["type"]
            when "message"
              content << Array(item["content"]).filter_map do |part|
                case part["type"]
                when "output_text" then part["text"]
                when "refusal" then part["refusal"]
                end
              end.join
            when "function_call"
              call_id = "#{item["call_id"]}|#{item["id"]}"
              tool_calls[call_id] = ToolCall.new(
                id: call_id,
                name: item["name"],
                arguments: parse_tool_call_arguments(item["arguments"])
              )
            end
          end

          usage = data["usage"] || {}
          cached_tokens = usage.dig("input_tokens_details", "cached_tokens") || 0

          Message.new(
            role: :assistant,
            content: content.empty? ? nil : content,
            tool_calls: tool_calls.empty? ? nil : tool_calls,
            tokens: Tokens.build(
              input: usage["input_tokens"].to_i - cached_tokens.to_i,
              output: usage["output_tokens"],
              cached: cached_tokens,
              cache_creation: 0,
              thinking: usage.dig("output_tokens_details", "reasoning_tokens")
            ),
            model_id: model_id,
            raw: response
          )
        end

        def parse_tool_call_arguments(arguments)
          case arguments
          when nil
            {}
          when String
            arguments.empty? ? {} : JSON.parse(arguments)
          when Hash
            arguments
          else
            {}
          end
        rescue JSON::ParserError
          arguments
        end

        class StreamState
          attr_accessor :model_id, :response_id, :usage, :status, :raw_response, :current_item,
            :current_text, :current_tool_call
          attr_reader :text, :tool_calls

          def initialize(model:)
            @model_id = model.id
            @text = +""
            @tool_calls = {}
          end

          def to_message(response)
            usage = @usage || {}
            cached_tokens = usage.dig("input_tokens_details", "cached_tokens") || 0
            Message.new(
              role: :assistant,
              content: text.empty? ? nil : text,
              tool_calls: tool_calls.empty? ? nil : tool_calls,
              tokens: Tokens.build(
                input: usage["input_tokens"].to_i - cached_tokens.to_i,
                output: usage["output_tokens"],
                cached: cached_tokens,
                cache_creation: 0,
                thinking: usage.dig("output_tokens_details", "reasoning_tokens")
              ),
              model_id: @model_id,
              raw: response
            )
          end
        end
      end
    end
  end
end
