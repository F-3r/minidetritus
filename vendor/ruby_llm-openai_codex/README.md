# RubyLLM OpenAI Codex Subscription Provider

OAuth-backed OpenAI Codex subscription access for RubyLLM.

This extension registers `:openai_codex` only when you load it:

```ruby
require "ruby_llm"
require "ruby_llm/openai_codex"
```

## Installation

Add the gem to your Gemfile:

```ruby
gem "ruby_llm-openai_codex"
```

For local development against the adjacent RubyLLM checkout:

```ruby
gem "ruby_llm", path: "../ruby_llm"
gem "ruby_llm-openai_codex", path: "."
```

## Login

Log in once and store the OAuth credential in `~/.ruby_llm/auth.json`:

```ruby
RubyLLM::Providers::OpenAICodex.login_with_callback!(timeout: 120)
```

`login!` is the same localhost callback flow with a shorter name:

```ruby
RubyLLM::Providers::OpenAICodex.login!(timeout: 120)
```

If your app wants to control the UX itself, use the explicit multi-step session API:

```ruby
session = RubyLLM::Providers::OpenAICodex.start_login
show_login_link(session.authorization_url)

session.finish!(authorization_response: params[:redirect_url_or_code])
```

Expired access tokens refresh automatically before requests. Refresh failures clear the stored credential so the next run can log in again.

## Chat Usage

Codex subscription models currently need an explicit provider and `assume_model_exists`:

```ruby
require "ruby_llm"
require "ruby_llm/openai_codex"

chat = RubyLLM::Chat.new(
  model: "gpt-5.3-codex",
  provider: :openai_codex,
  assume_model_exists: true
)

puts chat.ask("hello").content
```

## End-User Verification

Verify the install with a real Codex request:

```bash
ruby scripts/verify-install.rb
```

If no valid credential is available, the script starts the localhost OAuth login flow automatically. You can also point it at an explicit auth file:

```bash
ruby scripts/verify-install.rb --auth-file ~/.ruby_llm/auth.json
```

## Recording OAuth With VCR

OAuth integration specs use standard VCR behavior. If a cassette is missing, VCR records it on the first run. When recording needs a real Codex credential and no auth file is available yet, the integration test starts the localhost callback flow and waits for you to complete login in the browser.

```bash
bundle exec rspec
```

## Configuration

The provider registers these RubyLLM configuration options when `ruby_llm/openai_codex` is required:

```ruby
RubyLLM.configure do |config|
  config.openai_codex_auth_file = "~/.ruby_llm/auth.json"
  config.openai_codex_originator = "ruby_llm"
  config.openai_codex_api_base = "https://chatgpt.com/backend-api"
end
```

Supported options:

`openai_codex_api_base`, `openai_codex_auth_file`, `openai_codex_authorize_url`,
`openai_codex_client_id`, `openai_codex_expires_at`, `openai_codex_account_id`,
`openai_codex_originator`, `openai_codex_redirect_uri`, `openai_codex_refresh_token`,
`openai_codex_scope`, `openai_codex_token_url`, `openai_codex_access_token`.

You can also provide `openai_codex_access_token`, `openai_codex_refresh_token`,
`openai_codex_expires_at`, and `openai_codex_account_id` directly on the config instead
of using the auth file.

## Development

Run the test suite:

```bash
bundle exec rspec
```

Run formatting:

```bash
bundle exec standardrb
```

## License

The gem is available as open source under the terms of the MIT License.
