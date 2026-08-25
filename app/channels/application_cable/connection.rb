# app/channels/application_cable/connection.rb

module ApplicationCable
  class Connection < ActionCable::Connection::Base
    identified_by :current_user

    attr_accessor :current_jwt_payload

    DEBUG_LOGGING = false

    JWT_ALG = "HS256".freeze

    def connect
      token = request.params[:token].presence || bearer_token_from_headers

      if token.present?
        self.current_user, self.current_jwt_payload = find_verified_user(token)

        debug_log(
          "registered authenticated connection",
          user_id: current_user&.id,
          role: current_user&.role
        )
      else
        # Public Ask Mom is available before account creation, so its stream
        # needs a guest WebSocket. An absent token is allowed to connect as a
        # guest, but an invalid token is NEVER downgraded to guest access.
        self.current_user = nil
        self.current_jwt_payload = nil

        debug_log("registered guest connection")
      end
    end

    private

    def find_verified_user(token)
      RevokedTokenCleanup.call

      payload = decode_jwt(token)
      raise "Unauthorized: Invalid token" unless payload&.dig("user_id")

      jti = payload["jti"].to_s

      if jti.present? && RevokedToken.exists?(jti: jti)
        raise "Unauthorized: Token revoked"
      end

      user = User.find_by(id: payload["user_id"])
      raise "Unauthorized: Invalid user" unless user

      [user, payload]
    rescue StandardError => e
      Rails.logger.error(
        "[ActionCable] Connection rejected: #{e.message}"
      )

      reject_unauthorized_connection
    end

    def decode_jwt(token)
      secret =
        Rails.application.credentials.jwt_secret ||
        ENV["JWT_SECRET"]

      raise "Missing JWT secret" if secret.blank?

      decoded, =
        JWT.decode(
          token,
          secret,
          true,
          { algorithm: JWT_ALG }
        )

      decoded
    rescue JWT::DecodeError, JWT::ExpiredSignature
      nil
    end

    def bearer_token_from_headers
      auth_header = request.headers["Authorization"].to_s
      return nil unless auth_header.start_with?("Bearer ")

      auth_header.split(" ", 2).last
    end

    def debug_log(message, data = {})
      return unless DEBUG_LOGGING

      if data.present?
        Rails.logger.info(
          "[ActionCable] #{message} #{data.inspect}"
        )
      else
        Rails.logger.info(
          "[ActionCable] #{message}"
        )
      end
    end
  end
end