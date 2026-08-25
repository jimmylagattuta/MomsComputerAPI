# app/controllers/v1/revenuecat/customers_controller.rb

module V1
  module Revenuecat
    class CustomersController < ApplicationController
      include JwtAuth

      DEBUG_LOGGING = false

      before_action :authenticate_user!, only: [:link]

      def status
        app_user_id = params[:app_user_id].to_s.strip
        original_app_user_id = params[:original_app_user_id].to_s.strip
        guest_id = params[:guest_id].to_s.strip

        debug_log(
          "status lookup started",
          app_user_id_present: app_user_id.present?,
          original_app_user_id_present: original_app_user_id.present?,
          guest_id_present: guest_id.present?
        )

        link = find_link(
          app_user_id: app_user_id,
          original_app_user_id: original_app_user_id,
          guest_id: guest_id
        )

        debug_log(
          "status lookup completed",
          link_found: link.present?,
          active: active_link?(link),
          status: link&.status,
          linked: link&.user_id.present?
        )

        render json: {
          active: active_link?(link),
          status: link&.status || "unknown",
          app_user_id: link&.app_user_id,
          original_app_user_id: link&.original_app_user_id,
          guest_id: link&.guest_id,
          linked: link&.user_id.present?,
          linked_user_id: link&.user_id,
          product_id: link&.product_id,
          entitlement_key: link&.entitlement_key,
          expiration_at: link&.expiration_at
        }
      end

      def link
        app_user_id = params[:app_user_id].to_s.strip

        if app_user_id.blank?
          debug_log("link rejected: missing app_user_id")

          return render(
            json: { error: "missing_app_user_id" },
            status: :unprocessable_entity
          )
        end

        debug_log(
          "link started",
          user_id: current_user&.id,
          app_user_id_present: true
        )

        result = ::Revenuecat::CustomerLinker.new(
          user: current_user,
          app_user_id: app_user_id
        ).call

        debug_log(
          "link completed",
          user_id: current_user&.id
        )

        render json: result, status: :ok
      end

      private

      def find_link(app_user_id:, original_app_user_id:, guest_id:)
        if app_user_id.present?
          RevenuecatCustomerLink.find_by(app_user_id: app_user_id)
        elsif original_app_user_id.present?
          RevenuecatCustomerLink.find_by(
            original_app_user_id: original_app_user_id
          )
        elsif guest_id.present?
          RevenuecatCustomerLink.find_by(guest_id: guest_id)
        end
      end

      def active_link?(link)
        return false unless link

        active_statuses = [
          "active",
          "anonymous_active",
          "linked_active",
          "cancelled",
          "anonymous_cancelled",
          "linked_cancelled"
        ]

        active_statuses.include?(link.status.to_s) &&
          (link.expiration_at.blank? || link.expiration_at.future?)
      end

      def debug_log(message, data = nil)
        return unless DEBUG_LOGGING

        if data.present?
          Rails.logger.info("[RC_LINK] #{message} #{data.inspect}")
        else
          Rails.logger.info("[RC_LINK] #{message}")
        end
      end
    end
  end
end