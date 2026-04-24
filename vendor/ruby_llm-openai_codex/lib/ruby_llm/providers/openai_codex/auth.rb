# frozen_string_literal: true

require "fileutils"
require "openssl"
require "socket"
require "timeout"
require "uri"

module RubyLLM
  module Providers
    class OpenAICodex
      class Auth
        PROVIDER_ID = "openai-codex"
        CLIENT_ID = "app_EMoamEEZ73f0CkXaXp7hrann"
        AUTHORIZE_URL = "https://auth.openai.com/oauth/authorize"
        TOKEN_URL = "https://auth.openai.com/oauth/token"
        REDIRECT_URI = "http://localhost:1455/auth/callback"
        SCOPE = "openid profile email offline_access"
        JWT_CLAIM_PATH = "https://api.openai.com/auth"
        DEFAULT_ORIGINATOR = "codex_vscode"
        DEFAULT_AUTH_FILE = File.expand_path("~/.ruby_llm/auth.json")

        class LoginSession
          attr_reader :authorization_url, :state

          def initialize(auth:, verifier:, challenge:, state:, originator:)
            @auth = auth
            @verifier = verifier
            @state = state
            @originator = originator
            @authorization_url = auth.build_authorization_url(
              challenge: challenge,
              state: state,
              originator: originator
            )
            @callback_server = nil
          end

          def open_browser
            @auth.send(:open_authorization_url, authorization_url)
            authorization_url
          end

          def start_callback_server
            @callback_server ||= CallbackServer.new(@auth.send(:redirect_uri_for)).tap(&:start)
          end

          def wait_for_callback(timeout: nil)
            server = @callback_server || start_callback_server
            response = server.wait_for_callback(timeout: timeout)
            finish(authorization_response: response)
          ensure
            stop_callback_server
          end

          def finish(authorization_response:)
            parsed = @auth.parse_authorization_input(authorization_response.to_s)
            raise UnauthorizedError, "Missing authorization code" if parsed[:code].to_s.empty?

            if parsed[:state] && parsed[:state] != state
              raise UnauthorizedError, "State mismatch"
            end

            credential = @auth.exchange_authorization_code(
              code: parsed[:code],
              verifier: @verifier,
              originator: @originator
            )
            @auth.persist_credential(credential)
            credential
          end

          def stop_callback_server
            @callback_server&.stop
            @callback_server = nil
          end
        end

        class CallbackServer
          RESPONSE_BODY = <<~HTML
            <!DOCTYPE html>
            <html>
              <body>
                <p>Authentication received. You can close this window.</p>
              </body>
            </html>
          HTML

          def initialize(redirect_uri)
            uri = URI.parse(redirect_uri)
            unless uri.is_a?(URI::HTTP) && uri.host && uri.path && !uri.host.empty? && !uri.path.empty?
              raise UnauthorizedError, "Redirect URI must be an http(s) URL with a host and path"
            end

            @redirect_uri = uri
            @callback = nil
            @server = nil
            @thread = nil
            @mutex = Mutex.new
            @condition = ConditionVariable.new
          end

          def start
            return self if @server

            @server = TCPServer.new(@redirect_uri.host, @redirect_uri.port)
            @thread = Thread.new do
              loop do
                socket = @server.accept
                handle_connection(socket)
              rescue IOError, Errno::EBADF
                break
              end
            end
            self
          end

          def wait_for_callback(timeout: nil)
            start
            @mutex.synchronize do
              return @callback if @callback

              if timeout
                Timeout.timeout(timeout) { @condition.wait(@mutex) until @callback }
              else
                @condition.wait(@mutex) until @callback
              end
              @callback
            end
          rescue Timeout::Error
            raise UnauthorizedError, "Timed out waiting for OAuth redirect"
          end

          def stop
            @server&.close
            @thread&.join(1)
            @server = nil
            @thread = nil
          end

          private

          def handle_connection(socket)
            request_line = socket.gets.to_s
            method, target, = request_line.split(" ", 3)
            path, query = target.to_s.split("?", 2)

            consume_headers(socket)

            if method == "GET" && path == @redirect_uri.path
              callback = build_callback_url(query)
              @mutex.synchronize do
                @callback ||= callback
                @condition.broadcast
              end
              write_response(socket, 200, RESPONSE_BODY)
            else
              write_response(socket, 404, "Not found")
            end
          ensure
            socket&.close
          end

          def consume_headers(socket)
            loop do
              line = socket.gets
              break if line.nil? || line == "\r\n"
            end
          end

          def build_callback_url(query)
            uri = @redirect_uri.dup
            uri.query = query if query && !query.empty?
            uri.to_s
          end

          def write_response(socket, status, body)
            reason = (status == 200) ? "OK" : "Not Found"
            bytesize = body.bytesize
            socket.write("HTTP/1.1 #{status} #{reason}\r\n")
            socket.write("Content-Type: text/html; charset=utf-8\r\n")
            socket.write("Content-Length: #{bytesize}\r\n")
            socket.write("Connection: close\r\n")
            socket.write("\r\n")
            socket.write(body)
          end
        end

        class Credential
          attr_reader :access, :refresh, :expires, :account_id

          def initialize(access:, refresh:, expires:, account_id:)
            @access = access
            @refresh = refresh
            @expires = expires
            @account_id = account_id
          end

          def expired?(now = current_time_ms)
            expires.to_i <= now
          end

          def to_h
            {
              "type" => "oauth",
              "access" => access,
              "refresh" => refresh,
              "expires" => expires.to_i,
              "accountId" => account_id
            }
          end

          private

          def current_time_ms
            (Time.now.to_f * 1000).to_i
          end
        end

        class Store
          attr_reader :path

          def initialize(path:)
            @path = path
          end

          def credential
            with_locked_data do |data|
              build_credential(data[PROVIDER_ID])
            end
          end

          def save(credential)
            with_locked_data do |data|
              data[PROVIDER_ID] = credential.to_h
              data
            end
            credential
          end

          def delete
            with_locked_data do |data|
              data.delete(PROVIDER_ID)
              data
            end
          end

          private

          def with_locked_data
            FileUtils.mkdir_p(File.dirname(path))

            File.open(path, File::RDWR | File::CREAT, 0o600) do |file|
              file.flock(File::LOCK_EX)
              raw = file.read
              data = (raw.nil? || raw.strip.empty?) ? {} : JSON.parse(raw)
              result = yield data

              return result unless result.is_a?(Hash)

              file.rewind
              file.truncate(0)
              file.write(JSON.pretty_generate(result))
              file.flush
              begin
                file.fsync
              rescue
                nil
              end
              result
            end
          end

          def build_credential(raw)
            return nil unless raw.is_a?(Hash)
            return nil unless raw["type"] == "oauth"

            access = raw["access"].to_s
            refresh = raw["refresh"].to_s
            expires = raw["expires"]
            account_id = raw["accountId"].to_s

            return nil if access.empty? || refresh.empty? || account_id.empty?

            Credential.new(
              access: access,
              refresh: refresh,
              expires: expires.to_i,
              account_id: account_id
            )
          end
        end

        attr_reader :config

        def initialize(config = RubyLLM.config)
          @config = config
        end

        def login(open_browser: true, originator: nil, timeout: nil)
          login_with_callback(open_browser: open_browser, originator: originator, timeout: timeout)
        end

        def login_with_callback(open_browser: true, originator: nil, timeout: nil)
          session = start_login(originator: originator)
          session.open_browser if open_browser
          session.wait_for_callback(timeout: timeout)
        end

        def start_login(originator: nil)
          verifier, challenge, state = generate_pkce
          LoginSession.new(
            auth: self,
            verifier: verifier,
            challenge: challenge,
            state: state,
            originator: originator
          )
        end

        def delete_credential
          clear_credential_config
          store.delete
        end

        def current_credential
          credential = configured_credential
          raise UnauthorizedError, "OpenAI Codex is not authenticated. Run RubyLLM::Providers::OpenAICodex.login first." if credential.nil?

          return credential unless credential.expired?

          refreshed = refresh_credential(credential)
          persist_credential(refreshed)
          refreshed
        end

        def configured_credential
          credential = credential_from_config
          return credential if credential

          store.credential
        end

        def persist_credential(credential)
          if credential_from_config
            apply_credential_to_config(credential)
          else
            store.save(credential)
          end
          credential
        end

        def refresh_credential(credential)
          refresh_token(
            refresh_token: credential.refresh,
            originator: originator_for
          )
        rescue
          delete_credential
          raise
        end

        def refresh_token(refresh_token:, originator: nil)
          response = token_exchange_request(
            {
              grant_type: "refresh_token",
              refresh_token: refresh_token,
              client_id: client_id_for
            },
            originator:
          )
          credential_from_token_response(response)
        end

        def exchange_authorization_code(code:, verifier:, originator: nil)
          response = token_exchange_request(
            {
              grant_type: "authorization_code",
              client_id: client_id_for,
              code: code,
              code_verifier: verifier,
              redirect_uri: redirect_uri_for
            },
            originator:
          )
          credential_from_token_response(response)
        end

        def build_authorization_url(challenge:, state:, originator: nil)
          uri = URI.parse(authorize_url_for)
          uri.query = URI.encode_www_form(
            response_type: "code",
            client_id: client_id_for,
            redirect_uri: redirect_uri_for,
            scope: scope_for,
            code_challenge: challenge,
            code_challenge_method: "S256",
            state: state,
            id_token_add_organizations: "true",
            codex_cli_simplified_flow: "true",
            originator: originator_for(originator)
          )
          uri.to_s
        end

        def parse_authorization_input(input)
          value = input.to_s.strip
          return {} if value.empty?

          url = parse_url(value)
          return url if url

          if value.include?("#")
            code, state = value.split("#", 2)
            return {code: code, state: state}
          end

          if value.include?("code=")
            params = URI.decode_www_form(value).to_h
            return {
              code: params["code"],
              state: params["state"]
            }
          end

          {code: value}
        end

        private

        def auth_file_path
          config.openai_codex_auth_file || DEFAULT_AUTH_FILE
        end

        def store
          Store.new(path: auth_file_path)
        end

        def parse_url(value)
          uri = URI.parse(value)
          params = URI.decode_www_form(uri.query.to_s).to_h
          fragment_params = URI.decode_www_form(uri.fragment.to_s).to_h

          code = params["code"] || fragment_params["code"]
          state = params["state"] || fragment_params["state"]
          return nil if code.nil? && state.nil?

          {code: code, state: state}
        rescue URI::InvalidURIError
          nil
        end

        def credential_from_token_response(response)
          access = response["access_token"].to_s
          refresh = response["refresh_token"].to_s
          expires_in = response["expires_in"]

          raise UnauthorizedError, "Token response missing access_token" if access.empty?
          raise UnauthorizedError, "Token response missing refresh_token" if refresh.empty?
          raise UnauthorizedError, "Token response missing expires_in" if expires_in.nil?

          account_id = extract_account_id(access)
          raise UnauthorizedError, "Failed to extract accountId from token" if account_id.to_s.empty?

          Credential.new(
            access: access,
            refresh: refresh,
            expires: current_time_ms + expires_in.to_i * 1000,
            account_id: account_id
          )
        end

        def extract_account_id(token)
          payload = decode_jwt_payload(token)
          nested = payload[JWT_CLAIM_PATH]

          if nested.is_a?(Hash)
            account_id = nested["chatgpt_account_id"] || nested[:chatgpt_account_id]
            return account_id.to_s if account_id
          end

          direct = payload["#{JWT_CLAIM_PATH}.chatgpt_account_id"] || payload[:"https://api.openai.com/auth.chatgpt_account_id"]
          direct.to_s
        end

        def decode_jwt_payload(token)
          parts = token.to_s.split(".")
          raise UnauthorizedError, "Malformed JWT" unless parts.length == 3

          json = Base64.urlsafe_decode64(pad_base64(parts[1]))
          parsed = JSON.parse(json)
          parsed.is_a?(Hash) ? parsed : {}
        rescue ArgumentError, JSON::ParserError
          raise UnauthorizedError, "Malformed JWT"
        end

        def token_exchange_request(body, originator: nil)
          response = Faraday.new(url: token_url_for) do |f|
            f.request :url_encoded
            f.response :raise_error
            f.adapter :net_http
          end.post do |req|
            req.headers["Content-Type"] = "application/x-www-form-urlencoded"
            req.headers["originator"] = originator_for(originator)
            req.body = URI.encode_www_form(body)
          end

          JSON.parse(response.body)
        rescue Faraday::Error => e
          raise UnauthorizedError, "Codex OAuth token request failed: #{e.message}"
        rescue JSON::ParserError
          raise UnauthorizedError, "Codex OAuth token response was not valid JSON"
        end

        def generate_pkce
          verifier = Base64.urlsafe_encode64(SecureRandom.random_bytes(64), padding: false)
          challenge = Base64.urlsafe_encode64(
            OpenSSL::Digest::SHA256.digest(verifier),
            padding: false
          )
          [verifier, challenge, SecureRandom.hex(16)]
        end

        def open_authorization_url(url)
          command =
            if RUBY_PLATFORM.match?(/darwin/i)
              ["open", url]
            elsif RUBY_PLATFORM.match?(/linux/i)
              ["xdg-open", url]
            elsif RUBY_PLATFORM.match?(/mswin|mingw|cygwin/i)
              ["cmd", "/c", "start", "", url]
            end

          system(*command) if command
        rescue
          nil
        end

        def credential_from_config
          access = config.openai_codex_access_token
          refresh = config.openai_codex_refresh_token
          expires = config.openai_codex_expires_at
          account_id = config.openai_codex_account_id

          return nil if [access, refresh, expires, account_id].any?(&:nil?)

          Credential.new(
            access: access.to_s,
            refresh: refresh.to_s,
            expires: expires.to_i,
            account_id: account_id.to_s
          )
        end

        def apply_credential_to_config(credential)
          config.openai_codex_access_token = credential.access
          config.openai_codex_refresh_token = credential.refresh
          config.openai_codex_expires_at = credential.expires
          config.openai_codex_account_id = credential.account_id
        end

        def clear_credential_config
          config.openai_codex_access_token = nil
          config.openai_codex_refresh_token = nil
          config.openai_codex_expires_at = nil
          config.openai_codex_account_id = nil
        end

        def authorize_url_for
          config.openai_codex_authorize_url || AUTHORIZE_URL
        end

        def token_url_for
          config.openai_codex_token_url || TOKEN_URL
        end

        def redirect_uri_for
          config.openai_codex_redirect_uri || REDIRECT_URI
        end

        def client_id_for
          config.openai_codex_client_id || CLIENT_ID
        end

        def scope_for
          config.openai_codex_scope || SCOPE
        end

        def originator_for(override = nil)
          override || config.openai_codex_originator || DEFAULT_ORIGINATOR
        end

        def current_time_ms
          (Time.now.to_f * 1000).to_i
        end

        def pad_base64(value)
          value + ("=" * ((4 - value.length % 4) % 4))
        end
      end
    end
  end
end
