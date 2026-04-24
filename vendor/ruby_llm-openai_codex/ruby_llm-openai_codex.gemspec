# frozen_string_literal: true

require_relative "lib/ruby_llm/openai_codex/version"

Gem::Specification.new do |spec|
  spec.name = "ruby_llm-openai_codex"
  spec.version = RubyLLM::OpenAICodex::VERSION
  spec.authors = ["Fernando Martínez"]
  spec.email = ["F-3r@users.noreply.github.com"]

  spec.summary = "OpenAI Codex subscription provider for RubyLLM."
  spec.description = "Adds OAuth-backed OpenAI Codex subscription access to RubyLLM."
  spec.homepage = "https://github.com/F-3r/ruby_llm-openai_codex"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2.0"

  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"

  spec.files = Dir.glob("{lib,scripts,sig}/**/*", File::FNM_DOTMATCH).reject { |f| File.directory?(f) } +
    %w[CHANGELOG.md CODE_OF_CONDUCT.md LICENSE.txt README.md]
  spec.bindir = "exe"
  spec.executables = spec.files.grep(%r{\Aexe/}) { |f| File.basename(f) }
  spec.require_paths = ["lib"]

  spec.add_dependency "ruby_llm", "~> 1.14"

  # For more information and examples about making a new gem, check out our
  # guide at: https://bundler.io/guides/creating_gem.html
end
