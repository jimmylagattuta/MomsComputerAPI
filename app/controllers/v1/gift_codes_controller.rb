
# frozen_string_literal: true

module V1
  class GiftCodesController < ApplicationController
    include JwtAuth

    before_action :authenticate_user!

    def redeem
      code = params[:code].to_s.strip.upcase

      if code.blank?
        return render_error(
          "missing_code",
          "Please enter a gift code.",
          :unprocessable_entity
        )
      end

      if current_user.deleted?
        return render_error(
          "account_unavailable",
          "This account cannot redeem gift codes.",
          :forbidden
        )
      end

      # Our existing RevenueCat integration uses the
      # authenticated Rails User.id as the signed-in customer ID.
      app_user_id = current_user.id.to_s

      link = RevenuecatCustomerLink.find_by(
        app_user_id: app_user_id,
        user_id: current_user.id
      )

      unless link
        return render_error(
          "revenuecat_not_linked",
          "Please sign in to RevenueCat before redeeming a code.",
          :conflict
        )
      end

      gift = GiftCode.find_by(code: code)

      unless gift
        return render_error(
          "invalid_code",
          "This gift code is invalid.",
          :not_found
        )
      end

      reservation = nil

      gift.with_lock do
        if gift.redeemed?
          reservation = :redeemed
        elsif gift.revoked?
          reservation = :revoked
        elsif gift.redemption_started_at.present?
          reservation = :pending
        else
          now = Time.current

          gift.update!(
            redeemed_by_id: current_user.id,
            redemption_started_at: now,
            revenuecat_app_user_id: app_user_id,
            expires_at: gift.calculate_expiration(from: now),
            grant_status: "pending"
          )

          reservation = :created
        end
      end

      case reservation
      when :redeemed
        return render_error(
          "already_redeemed",
          "This gift code has already been redeemed.",
          :conflict
        )
      when :revoked
        return render_error(
          "revoked_code",
          "This gift code has been revoked.",
          :conflict
        )
      when :pending
        return render_error(
          "redemption_pending",
          "This gift code is being processed. Please contact support if it remains pending.",
          :conflict
        )
      end

      result = ::Revenuecat::GiftEntitlementGranter.new(
        app_user_id: app_user_id,
        expires_at: gift.expires_at
      ).call

      if result.success?
        gift.with_lock do
          gift.update!(
            grant_status: "confirmed",
            redeemed_at: Time.current
          )
        end

        return render json: {
          success: true,
          message: "Your Premium gift has been activated!",
          entitlement: "pro",
          duration: gift.duration,
          expires_at: gift.expires_at
        }, status: :ok
      end

      if result.uncertain?
        gift.update!(grant_status: "uncertain")

        return render_error(
          "grant_unconfirmed",
          "We could not confirm activation. Your code is reserved while support verifies it.",
          :service_unavailable
        )
      end

      # Definitive rejection: preserve the attempt for review.
      # Do not automatically reissue the code.
      gift.update!(grant_status: "rejected")

      render_error(
        "grant_rejected",
        "RevenueCat could not activate this gift. Please contact support.",
        :bad_gateway
      )
    rescue => e
      Rails.logger.error(
        "[GiftRedeem] #{e.class}: #{e.message}"
      )

      # A failure after reservation may have happened after
      # RevenueCat accepted the grant. Never release it blindly.
      if defined?(gift) && gift&.persisted?
        begin
          gift.with_lock do
            if gift.redemption_started_at.present? &&
               gift.redeemed_at.nil? &&
               gift.grant_status == "pending"
              gift.update!(grant_status: "uncertain")
            end
          end
        rescue => update_error
          Rails.logger.error(
            "[GiftRedeem] Recovery failed: #{update_error.class}: #{update_error.message}"
          )
        end
      end

      render_error(
        "redemption_failed",
        "We could not complete redemption. Please contact support before retrying.",
        :internal_server_error
      )
    end

    private

    def render_error(error, message, status)
      render json: {
        success: false,
        error: error,
        message: message
      }, status: status
    end
  end
end