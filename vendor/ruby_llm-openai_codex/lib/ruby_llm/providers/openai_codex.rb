# frozen_string_literal: true

module RubyLLM
  module Providers
    # OpenAI Codex subscription-backed provider.
    class OpenAICodex < OpenAI
      include OpenAICodex::Responses

      def api_base
        @config.openai_codex_api_base || "https://chatgpt.com/backend-api"
      end

      def completion_url
        "codex/responses"
      end

      def stream_url
        completion_url
      end

      def headers
        credential = self.class.current_credential(@config)

        {
          "Authorization" => "Bearer #{credential.access}",
          "chatgpt-account-id" => credential.account_id,
          "originator" => @config.openai_codex_originator || Auth::DEFAULT_ORIGINATOR,
          "OpenAI-Beta" => "responses=experimental"
        }
      end

      def complete(messages, tools:, temperature:, model:, params: {}, headers: {}, schema: nil, thinking: nil,
        tool_prefs: nil, &)
        normalized_temperature = maybe_normalize_temperature(temperature, model)
        Responses.complete(
          @connection,
          messages,
          tools: tools,
          temperature: normalized_temperature,
          model: model,
          params: params,
          headers: headers.merge(
            "accept" => "text/event-stream",
            "content-type" => "application/json"
          ),
          schema: schema,
          thinking: thinking,
          tool_prefs: tool_prefs,
          &
        )
      end

      def parse_error(response)
        body = response.body
        body = JSON.parse(body) if body.is_a?(String) && !body.empty?
        body.dig("error", "message") if body.is_a?(Hash)
      rescue JSON::ParserError
        nil
      end

      def list_models
        RubyLLM::Models.read_from_json.select do |model|
          model.provider == "openai" && (model.id.to_s.match?(/codex/i) || model.family.to_s.match?(/codex/i))
        end.map do |model|
          Model::Info.new(model.to_h.merge(provider: self.class.slug))
        end
      end

      class << self
        def slug
          "openai_codex"
        end

        def configuration_options
          %i[
            openai_codex_api_base
            openai_codex_auth_file
            openai_codex_authorize_url
            openai_codex_client_id
            openai_codex_expires_at
            openai_codex_account_id
            openai_codex_originator
            openai_codex_redirect_uri
            openai_codex_refresh_token
            openai_codex_scope
            openai_codex_token_url
            openai_codex_access_token
          ]
        end

        def configuration_requirements
          []
        end

        def configured?(_config)
          true
        end

        def assume_models_exist?
          true
        end

        def login(config = RubyLLM.config, open_browser: true, originator: nil, timeout: nil)
          Auth.new(config).login(
            open_browser: open_browser,
            originator: originator,
            timeout: timeout
          )
        end

        def login_with_callback(config = RubyLLM.config, open_browser: true, originator: nil, timeout: nil)
          Auth.new(config).login_with_callback(
            open_browser: open_browser,
            originator: originator,
            timeout: timeout
          )
        end

        def start_login(config = RubyLLM.config, originator: nil)
          Auth.new(config).start_login(originator: originator)
        end

        def logout(config = RubyLLM.config)
          Auth.new(config).delete_credential
        end

        def current_credential(config = RubyLLM.config)
          Auth.new(config).current_credential
        end

        def refresh_credential(config = RubyLLM.config)
          auth = Auth.new(config)
          credential = auth.configured_credential
          raise UnauthorizedError, "OpenAI Codex is not authenticated. Run RubyLLM::Providers::OpenAICodex.login first." if credential.nil?

          refreshed = auth.refresh_credential(credential)
          auth.persist_credential(refreshed)
          refreshed
        end
      end
    end
  end
end
