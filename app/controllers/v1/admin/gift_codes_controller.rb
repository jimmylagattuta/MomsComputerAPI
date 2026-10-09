
module V1
  module Admin
    class GiftCodesController < BaseController
      MAX_BATCH_SIZE = 100

      # GET /v1/admin/gift_codes
      def index
        gift_codes = GiftCode
          .order(created_at: :desc)
          .limit(500)

        render json: {
          gift_codes: gift_codes.map { |gift| gift_payload(gift) }
        }
      end

      # POST /v1/admin/gift_codes
      def create
        duration = params[:duration].to_s
        quantity = Integer(params[:quantity] || 1, exception: false)

        unless GiftCode::DURATIONS.key?(duration)
          return render json: {
            error: "invalid_duration",
            message: "Please select a valid gift code duration."
          }, status: :unprocessable_entity
        end

        unless quantity && quantity.between?(1, MAX_BATCH_SIZE)
          return render json: {
            error: "invalid_quantity",
            message: "Quantity must be between 1 and #{MAX_BATCH_SIZE}."
          }, status: :unprocessable_entity
        end

        gift_codes = []

        GiftCode.transaction do
          quantity.times do
            gift_codes << GiftCode.create!(duration: duration)
          end
        end

        render json: {
          message: "#{gift_codes.length} gift code(s) generated successfully.",
          gift_codes: gift_codes.map { |gift| gift_payload(gift) }
        }, status: :created
      rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
        Rails.logger.error(
          "[GiftCodes] Generation failed: #{e.class}: #{e.message}"
        )

        render json: {
          error: "generation_failed",
          message: "Unable to generate gift codes. Please try again."
        }, status: :unprocessable_entity
      end

      # POST /v1/admin/gift_codes/:id/revoke
      def revoke
        gift = GiftCode.find(params[:id])

        gift.with_lock do
          unless gift.available?
            return render json: {
              error: "code_unavailable",
              message: "This gift code is already redeemed, revoked, or being processed."
            }, status: :unprocessable_entity
          end

          gift.update!(revoked_at: Time.current)
        end

        render json: {
          message: "Gift code revoked successfully.",
          gift_code: gift_payload(gift)
        }
      end

      private

      def gift_payload(gift)
        {
          id: gift.id,
          code: gift.code,
          duration: gift.duration,
          status: gift_status(gift),
          grant_status: gift.grant_status,
          redeemed_by_id: gift.redeemed_by_id,
          redeemed_at: gift.redeemed_at,
          redemption_started_at: gift.redemption_started_at,
          revenuecat_app_user_id: gift.revenuecat_app_user_id,
          expires_at: gift.expires_at,
          revoked_at: gift.revoked_at,
          created_at: gift.created_at,
          updated_at: gift.updated_at
        }
      end

      def gift_status(gift)
        return "redeemed" if gift.redeemed?
        return "revoked" if gift.revoked?

        if gift.redemption_started_at.present?
          return gift.grant_status.presence || "pending"
        end

        "available"
      end
    end
  end
end
