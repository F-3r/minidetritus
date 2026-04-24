#!/usr/bin/env ruby
# frozen_string_literal: true

require "bundler/setup"
require "optparse"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "ruby_llm/openai_codex"

$stdout.sync = true
$stderr.sync = true

options = {
  auth_file: ENV["OPENAI_CODEX_AUTH_FILE"]
}

OptionParser.new do |parser|
  parser.banner = "Usage: ruby scripts/verify-install.rb [options]"

  parser.on("--auth-file PATH", "Use a specific Codex auth file") { |value| options[:auth_file] = value }
end.parse!

def pass(message)
  puts "[ok] #{message}"
end

def fail!(message)
  warn "[fail] #{message}"
  exit 1
end

RubyLLM.configure do |config|
  config.openai_codex_auth_file = options[:auth_file] if options[:auth_file]
end

provider = RubyLLM::Provider.providers[:openai_codex]
fail!("ruby_llm/openai_codex did not register :openai_codex") unless provider == RubyLLM::Providers::OpenAICodex

pass "loaded ruby_llm/openai_codex"

begin
  credential = begin
    provider.current_credential(RubyLLM.config)
  rescue
    provider.login_with_callback!(RubyLLM.config, timeout: 120)
    pass "OAuth login completed"
    provider.current_credential(RubyLLM.config)
  end
  pass "authenticated account #{credential.account_id}"

  chat = RubyLLM::Chat.new(
    model: "gpt-5.3-codex",
    provider: :openai_codex,
    assume_model_exists: true
  )

  response = chat.ask("Reply with only: ruby_llm openai_codex ok")
  content = response.content.to_s.strip
  fail!("Codex returned an empty response") if content.empty?

  pass "live Codex request succeeded with #{chat.model.id}"
  puts
  puts content
rescue => error
  fail!(error.message)
end
