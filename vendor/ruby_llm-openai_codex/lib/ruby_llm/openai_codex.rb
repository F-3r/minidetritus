# frozen_string_literal: true

require "ruby_llm"

require_relative "openai_codex/version"

module RubyLLM
  module Providers
    class OpenAICodex < OpenAI; end
  end
end

require_relative "providers/openai_codex/auth"
require_relative "providers/openai_codex/responses"
require_relative "providers/openai_codex"

RubyLLM::Provider.register :openai_codex, RubyLLM::Providers::OpenAICodex
