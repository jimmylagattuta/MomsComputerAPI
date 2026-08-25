# app/controllers/v1/auth/auth_controller.rb

module V1
  module Auth
    class AuthController < ApplicationController
      include JwtAuth

      DEBUG_LOGGING = false

      before_action :authenticate_user!, only: [:logout, :change_password]

      DEFAULT_MONTHLY_CALL_LIMIT = 1

      def signup
        permitted = signup_params
        phone_verification_token = permitted.delete(:phone_verification_token)

        unless valid_phone_verification_token?(
          token: phone_verification_token,
          phone: permitted[:phone]
        )
          debug_log(
            "signup blocked: missing/invalid phone verification token",
            phone_present: permitted[:phone].present?,
            email_present: permitted[:email].present?
          )

          return render json: {
            error: "phone_verification_required",
            details: ["Phone verification is required"]
          }, status: :unprocessable_entity
        end

        user = User.new(permitted)
        user.role ||= "senior"
        user.status ||= "active"
        user.phone_verified_at = Time.current

        if user.save
          begin
            UserMailer.welcome_email(user).deliver_later
          rescue => e
            Rails.logger.error(
              "[AUTH] welcome email failed user_id=#{user.id}: " \
              "#{e.class} - #{e.message}"
            )
          end

          token = jwt_for(user)

          debug_log(
            "signup succeeded",
            user_id: user.id,
            role: user.role
          )

          render json: {
            token: token,
            user: user_payload(user)
          }, status: :created
        else
          debug_log(
            "signup validation failed",
            error_count: user.errors.count
          )

          render json: {
            error: "validation_error",
            details: user.errors.full_messages
          }, status: :unprocessable_entity
        end
      end

      def login
        user = User.find_by(
          email: login_params[:email]&.downcase
        )

        if user&.deleted?
          debug_log(
            "deleted account login blocked",
            user_id: user.id
          )

          return render json: {
            error: "invalid_credentials"
          }, status: :unauthorized
        end

        if user&.authenticate(login_params[:password])
          user.update(
            last_login_at: Time.current,
            last_seen_at: Time.current
          )

          user.reload

          token = jwt_for(user)

          debug_log(
            "login succeeded",
            user_id: user.id,
            role: user.role
          )

          render json: {
            token: token,
            user: user_payload(user)
          }
        else
          debug_log(
            "login failed",
            email_present: login_params[:email].present?
          )

          render json: {
            error: "invalid_credentials"
          }, status: :unauthorized
        end
      end

      def logout
        token = bearer_token
        payload = token.present? ? decode_jwt(token) : nil

        return render(
          json: { error: "missing_token" },
          status: :unauthorized
        ) unless token

        return render(
          json: { error: "invalid_token" },
          status: :unauthorized
        ) unless payload

        jti = payload["jti"].to_s
        exp = payload["exp"].to_i

        if jti.blank? || exp.zero?
          return render(
            json: { error: "invalid_token" },
            status: :unauthorized
          )
        end

        RevokedToken.create!(
          jti: jti,
          expires_at: Time.at(exp)
        )

        # Intentionally do not log the JWT jti.
        debug_log(
          "logout succeeded",
          user_id: payload["user_id"]
        )

        render json: { ok: true }
      rescue ActiveRecord::RecordNotUnique
        debug_log(
          "logout token already revoked",
          user_id: payload&.dig("user_id")
        )

        render json: { ok: true }
      end

      def change_password
        debug_log(
          "change_password requested",
          user_id: current_user&.id,
          current_password_present:
            change_password_params[:current_password].present?,
          new_password_present:
            change_password_params[:password].present?,
          confirmation_present:
            change_password_params[:password_confirmation].present?
        )

        unless current_user.authenticate(
          change_password_params[:current_password]
        )
          debug_log(
            "current password check failed",
            user_id: current_user&.id
          )

          return render json: {
            error: "invalid_current_password",
            message: "Current password is incorrect"
          }, status: :unprocessable_entity
        end

        if change_password_params[:current_password] ==
           change_password_params[:password]
          debug_log(
            "new password matched current password",
            user_id: current_user&.id
          )

          return render json: {
            error: "password_unchanged",
            message: "New password must be different from your current password"
          }, status: :unprocessable_entity
        end

        if current_user.update(
          password: change_password_params[:password],
          password_confirmation:
            change_password_params[:password_confirmation]
        )
          Rails.logger.info(
            "[AUTH] password updated user_id=#{current_user.id}"
          )

          render json: {
            ok: true,
            message: "Your password has been updated successfully"
          }
        else
          debug_log(
            "password update validation failed",
            user_id: current_user&.id,
            error_count: current_user.errors.count
          )

          render json: {
            error: "validation_error",
            details: current_user.errors.full_messages,
            message: current_user.errors.full_messages.to_sentence
          }, status: :unprocessable_entity
        end
      end

      private

      def signup_params
        params.require(:user).permit(
          :email,
          :password,
          :password_confirmation,
          :first_name,
          :last_name,
          :phone,
          :phone_verification_token,
          :preferred_name,
          :preferred_language,
          :timezone
        ).tap do |p|
          p[:email] = p[:email].to_s.downcase

          if p[:phone].present?
            p[:phone] = normalize_phone_for_signup(p[:phone])
          end
        end
      end

      def login_params
        params.require(:user).permit(
          :email,
          :password
        ).tap do |p|
          p[:email] = p[:email].to_s.downcase
        end
      end

      def change_password_params
        if params[:auth].present?
          params.require(:auth).permit(
            :current_password,
            :password,
            :password_confirmation
          )
        else
          params.permit(
            :current_password,
            :password,
            :password_confirmation
          )
        end
      end

      def jwt_for(user)
        encode_jwt(
          {
            user_id: user.id,
            role: user.role
          },
          exp: 30.days.from_now
        )
      end

      def user_payload(user)
        call_usage = call_usage_payload_for(user)

        {
          id: user.id,
          email: user.email,
          role: user.role,
          status: user.status,
          first_name: user.first_name,
          last_name: user.last_name,
          phone: user.phone,
          preferred_name: user.preferred_name,
          preferred_language: user.preferred_language,
          timezone: user.timezone,
          date_of_birth: user.date_of_birth,
          marketing_opt_in: user.marketing_opt_in,
          created_at: user.created_at,
          updated_at: user.updated_at,
          last_login_at: user.last_login_at,
          last_seen_at: user.last_seen_at,
          phone_verified_at: user.phone_verified_at,

          # Backend/Rails premium access for the mobile app gate
          support_subscription_active:
            support_subscription_active_for(user),

          support_calls_unlimited:
            call_usage[:support_calls_unlimited],

          # Call usage fields for the mobile app settings menu
          current_calls_this_month:
            call_usage[:current_calls_this_month],

          monthly_call_limit:
            call_usage[:monthly_call_limit],

          calls_left_this_month:
            call_usage[:calls_left_this_month],

          # Extra debug-friendly fields
          active_call_cycle_id:
            call_usage[:active_call_cycle_id],

          call_cycle_start_at:
            call_usage[:call_cycle_start_at],

          call_cycle_end_at:
            call_usage[:call_cycle_end_at]
        }
      end

      def phone_verification_verifier
        Rails.application.message_verifier(
          "phone_verification"
        )
      end

      def valid_phone_verification_token?(token:, phone:)
        return false if token.blank?
        return false if phone.blank?

        data = phone_verification_verifier.verify(token)

        return false unless data.is_a?(Hash)

        token_phone =
          data[:phone] || data["phone"]

        token_purpose =
          data[:purpose] || data["purpose"]

        token_exp =
          data[:exp] || data["exp"]

        return false unless token_purpose.to_s == "phone_verification"
        return false unless token_phone.to_s == phone.to_s
        return false if token_exp.to_i <= Time.current.to_i

        true
      rescue ActiveSupport::MessageVerifier::InvalidSignature
        false
      rescue => e
        Rails.logger.error(
          "[AUTH] phone verification token check failed: " \
          "#{e.class} - #{e.message}"
        )

        false
      end

      def normalize_phone_for_signup(value)
        digits = value.to_s.gsub(/\D/, "")

        if digits.length == 11 && digits.start_with?("1")
          digits = digits[1..]
        end

        return value if digits.length != 10

        "+1#{digits}"
      end

      def support_subscription_active_for(user)
        return false unless user
        return true if admin_user?(user)

        if user.respond_to?(:support_subscription_active?)
          user.support_subscription_active?
        else
          false
        end
      rescue => e
        Rails.logger.error(
          "[AUTH] support_subscription_active_for failed " \
          "user_id=#{user&.id}: #{e.class} - #{e.message}"
        )

        false
      end

      def call_usage_payload_for(user)
        return default_call_usage_payload unless user

        active_cycle =
          active_support_call_cycle_for(user)

        unlimited =
          support_calls_unlimited_for(user)

        calls_allowed =
          if unlimited
            999
          elsif active_cycle
            active_cycle.calls_allowed.to_i
          else
            DEFAULT_MONTHLY_CALL_LIMIT
          end

        calls_used =
          if active_cycle
            active_cycle.calls_used.to_i
          else
            0
          end

        calls_left =
          [calls_allowed - calls_used, 0].max

        debug_log(
          "call usage payload",
          user_id: user.id,
          cycle_id: active_cycle&.id,
          calls_used: calls_used,
          calls_allowed: calls_allowed,
          calls_left: calls_left,
          unlimited: unlimited
        )

        {
          current_calls_this_month: calls_used,
          monthly_call_limit: calls_allowed,
          support_calls_unlimited: unlimited,
          calls_left_this_month: calls_left,
          active_call_cycle_id: active_cycle&.id,
          call_cycle_start_at: active_cycle&.cycle_start_at,
          call_cycle_end_at: active_cycle&.cycle_end_at
        }
      rescue => e
        Rails.logger.error(
          "[AUTH] call_usage_payload_for failed " \
          "user_id=#{user&.id}: #{e.class} - #{e.message}"
        )

        default_call_usage_payload
      end

      def active_support_call_cycle_for(user)
        return nil unless defined?(SupportCallCycle)

        SupportCallCycle
          .where(user_id: user.id)
          .where(
            "cycle_start_at <= ? AND cycle_end_at >= ?",
            Time.current,
            Time.current
          )
          .order(cycle_start_at: :desc)
          .first
      rescue => e
        Rails.logger.error(
          "[AUTH] active_support_call_cycle_for failed " \
          "user_id=#{user&.id}: #{e.class} - #{e.message}"
        )

        nil
      end

      def default_call_usage_payload
        {
          current_calls_this_month: 0,
          monthly_call_limit: DEFAULT_MONTHLY_CALL_LIMIT,
          calls_left_this_month: DEFAULT_MONTHLY_CALL_LIMIT,
          support_calls_unlimited: false,
          active_call_cycle_id: nil,
          call_cycle_start_at: nil,
          call_cycle_end_at: nil
        }
      end

      def support_calls_unlimited_for(user)
        return false unless user

        if user.respond_to?(:support_calls_unlimited?)
          return user.support_calls_unlimited?
        end

        admin_user?(user) ||
          support_subscription_active_for(user)
      rescue => e
        Rails.logger.error(
          "[AUTH] support_calls_unlimited_for failed " \
          "user_id=#{user&.id}: #{e.class} - #{e.message}"
        )

        false
      end

      def admin_user?(user)
        user.role.to_s == "admin" ||
          user.role.to_s == "super_admin" ||
          (user.respond_to?(:admin?) && user.admin?)
      end

      def debug_log(message, data = {})
        return unless DEBUG_LOGGING

        if data.present?
          Rails.logger.info(
            "[AUTH] #{message} #{data.inspect}"
          )
        else
          Rails.logger.info(
            "[AUTH] #{message}"
          )
        end
      end
    end
  end
end