
# frozen_string_literal: true

require "net/http"
require "uri"
require "json"

module Revenuecat
  class GiftEntitlementGranter
    API_BASE_URL = "https://api.revenuecat.com/v2"

    Result = Struct.new(
      :success,
      :status_code,
      :error,
      :uncertain,
      keyword_init: true
    ) do
      def success?
        success == true
      end

      def uncertain?
        uncertain == true
      end
    end

    def initialize(app_user_id:, expires_at:)
      @app_user_id = app_user_id.to_s.strip
      @expires_at = expires_at
    end

    def call
      validate_configuration!

      uri = URI.parse(
        "#{API_BASE_URL}/projects/" \
        "#{URI.encode_www_form_component(project_id)}/customers/" \
        "#{URI.encode_www_form_component(@app_user_id)}/" \
        "actions/grant_entitlement"
      )

      request = Net::HTTP::Post.new(uri)
      request["Authorization"] = "Bearer #{api_key}"
      request["Accept"] = "application/json"
      request["Content-Type"] = "application/json"

      request.body = {
        entitlement_id: entitlement_id,
        expires_at: (@expires_at.to_f * 1000).round
      }.to_json

      response = Net::HTTP.start(
        uri.host,
        uri.port,
        use_ssl: true,
        open_timeout: 8,
        read_timeout: 12,
        write_timeout: 12
      ) do |http|
        http.request(request)
      end

      status = response.code.to_i

      if status == 201
        Rails.logger.info(
          "[GiftGrant] RevenueCat grant accepted " \
          "customer=#{@app_user_id}"
        )

        return Result.new(
          success: true,
          status_code: status,
          uncertain: false
        )
      end

      Rails.logger.error(
        "[GiftGrant] RevenueCat grant not confirmed " \
        "status=#{status} customer=#{@app_user_id}"
      )

      Result.new(
        success: false,
        status_code: status,
        error: "revenuecat_grant_failed",
        uncertain: uncertain_status?(status)
      )
    rescue Net::OpenTimeout,
           Net::ReadTimeout,
           Net::WriteTimeout,
           Timeout::Error,
           SocketError,
           Errno::ECONNRESET,
           Errno::ECONNREFUSED,
           Errno::ETIMEDOUT,
           Errno::EHOSTUNREACH,
           Errno::ENETUNREACH,
           EOFError,
           IOError,
           OpenSSL::SSL::SSLError => e

      Rails.logger.error(
        "[GiftGrant] Uncertain network result: " \
        "#{e.class}: #{e.message}"
      )

      Result.new(
        success: false,
        error: "revenuecat_network_error",
        uncertain: true
      )
    end

    private

    def uncertain_status?(status)
      status >= 500 ||
        status == 429 ||
        status == 423 ||
        status == 408
    end

    def api_key
      ENV.fetch("REVENUECAT_GIFT_API_KEY")
    end

    def project_id
      ENV.fetch("REVENUECAT_PROJECT_ID")
    end

    def entitlement_id
      ENV.fetch("REVENUECAT_PRO_ENTITLEMENT_ID")
    end

    def validate_configuration!
      if @app_user_id.blank?
        raise ArgumentError, "Missing RevenueCat customer ID"
      end

      unless @expires_at.respond_to?(:future?)
        raise ArgumentError, "Missing expiration"
      end

      unless @expires_at.future?
        raise ArgumentError, "Expiration must be in the future"
      end

      %w[
        REVENUECAT_GIFT_API_KEY
        REVENUECAT_PROJECT_ID
        REVENUECAT_PRO_ENTITLEMENT_ID
      ].each do |name|
        if ENV[name].blank?
          raise ArgumentError, "Missing #{name}"
        end
      end
    end
  end
end
