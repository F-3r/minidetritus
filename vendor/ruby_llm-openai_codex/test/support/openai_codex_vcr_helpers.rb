# frozen_string_literal: true

module OpenAICodexVcrHelpers
  FIXTURE_ACCOUNT_ID = "72f7e665-5f7f-4f95-8b6b-1a2c42e9d3af"
  FIXTURE_REFRESH_TOKEN = "vcr-refresh-token"

  def build_jwt(account_id:)
    header = Base64.urlsafe_encode64({alg: "none", typ: "JWT"}.to_json, padding: false)
    payload = Base64.urlsafe_encode64(
      {
        "https://api.openai.com/auth" => {
          "chatgpt_account_id" => account_id
        }
      }.to_json,
      padding: false
    )

    [header, payload, "signature"].join(".")
  end

  module_function :build_jwt

  def oauth_token_response?(interaction)
    interaction.request.uri == "https://auth.openai.com/oauth/token" &&
      interaction.response.body&.include?("\"access_token\"")
  end

  def normalize_oauth_token_response!(interaction)
    body = JSON.parse(interaction.response.body)
    body["access_token"] = build_jwt(account_id: FIXTURE_ACCOUNT_ID)
    body["refresh_token"] = FIXTURE_REFRESH_TOKEN
    body["id_token"] = build_jwt(account_id: FIXTURE_ACCOUNT_ID) if body.key?("id_token")
    interaction.response.body = JSON.generate(body)
  rescue JSON::ParserError
    nil
  end

  module_function :oauth_token_response?, :normalize_oauth_token_response!

  def cassette_path(name)
    File.expand_path("../../spec/fixtures/vcr_cassettes/#{name}.yml", __dir__)
  end

  def cassette_recorded?(name)
    File.exist?(cassette_path(name))
  end

  def auth_file_available?(auth_file)
    File.open(auth_file, File::RDWR) { true }
  rescue Errno::ENOENT, Errno::EACCES, Errno::EPERM
    false
  end

  def configure_request_credentials!(cassette_name, auth_file:, expires_at: (Time.now.to_i + 3600) * 1000)
    if cassette_recorded?(cassette_name)
      RubyLLM.configure do |config|
        config.request_timeout = 30
        config.max_retries = 0
        config.openai_codex_auth_file = nil
        config.openai_codex_access_token = build_jwt(account_id: FIXTURE_ACCOUNT_ID)
        config.openai_codex_refresh_token = FIXTURE_REFRESH_TOKEN
        config.openai_codex_account_id = FIXTURE_ACCOUNT_ID
        config.openai_codex_expires_at = expires_at
      end
      return
    end

    unless auth_file_available?(auth_file) || !ENV.fetch("OPENAI_CODEX_ACCESS_TOKEN", "").empty?
      config = RubyLLM::Configuration.new
      config.request_timeout = 30
      config.max_retries = 0
      config.openai_codex_auth_file = auth_file

      RubyLLM::Providers::OpenAICodex.login_with_callback(config, timeout: 300)
    end

    RubyLLM.configure do |config|
      config.request_timeout = 30
      config.max_retries = 0
      config.openai_codex_auth_file = auth_file
      config.openai_codex_access_token = nil
      config.openai_codex_refresh_token = nil
      config.openai_codex_account_id = nil
      config.openai_codex_expires_at = nil
    end
  end

  def build_chat(model:)
    RubyLLM::Chat.new(
      model: model,
      provider: :openai_codex,
      assume_model_exists: true
    )
  end
end
