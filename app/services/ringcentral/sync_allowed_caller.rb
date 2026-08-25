# app/services/ringcentral/sync_allowed_caller.rb

module Ringcentral
  class SyncAllowedCaller
    DEBUG_LOGGING = false

    def self.call(user_arg = nil, user: nil)
      resolved_user = user_arg || user

      new(resolved_user).call
    end

    def initialize(user)
      @user = user
    end

    def call
      return failure!("missing_user") unless user.present?
      return failure!("missing_phone") if normalized_phone.blank?

      debug_log(
        "allowing caller",
        user_id: user.id
      )

      result = Ringcentral::UnblockPhoneNumber.call(normalized_phone)

      debug_log(
        "complete",
        user_id: user.id,
        success: result_value(result, :success),
        already_unblocked: result_value(result, :already_unblocked),
        deleted_count: result_value(result, :deleted_count)
      )

      result
    rescue StandardError => e
      Rails.logger.error(
        "[RingCentral Sync Allowed Caller] FAILED " \
        "user_id=#{user&.id} #{e.class}: #{e.message}"
      )

      Rails.logger.error(
        e.backtrace.first(10).join("\n")
      ) if e.backtrace.present?

      {
        success: false,
        user_id: user&.id,
        error_class: e.class.name,
        error_message: e.message
      }
    end

    private

    attr_reader :user

    def normalized_phone
      @normalized_phone ||= user&.phone.to_s.strip.presence
    end

    def failure!(reason)
      Rails.logger.error(
        "[RingCentral Sync Allowed Caller] Cannot sync " \
        "user_id=#{user&.id} reason=#{reason}"
      )

      {
        success: false,
        user_id: user&.id,
        error_class: "ValidationError",
        error_message: reason
      }
    end

    def result_value(result, key)
      return nil unless result.respond_to?(:[])

      result[key] || result[key.to_s]
    rescue
      nil
    end

    def debug_log(message, data = {})
      return unless DEBUG_LOGGING

      Rails.logger.info(
        "[RingCentral Sync Allowed Caller] #{message} #{data.inspect}"
      )
    end
  end
end