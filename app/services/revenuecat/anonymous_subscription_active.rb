# app/services/revenuecat/anonymous_subscription_active.rb
# frozen_string_literal: true

module Revenuecat
  class AnonymousSubscriptionActive
    ACTIVE_STATUSES = %w[
      anonymous_active
      anonymous_cancelled
    ].freeze

    def self.call(guest_id:, app_user_id: nil)
      new(
        guest_id: guest_id,
        app_user_id: app_user_id
      ).call
    end

    def initialize(guest_id:, app_user_id: nil)
      @guest_id = guest_id.to_s.strip.presence
      @app_user_id = app_user_id.to_s.strip.presence
    end

    def call
      return false if @guest_id.blank? && @app_user_id.blank?

      base_scope =
        RevenuecatCustomerLink.where(user_id: nil)

      seed_link = find_seed_link(base_scope)

      return false unless seed_link

      identity_ids = [
        @app_user_id,
        seed_link.app_user_id,
        seed_link.original_app_user_id
      ]
        .compact
        .map(&:to_s)
        .map(&:strip)
        .reject(&:blank?)
        .uniq

      candidate_scope =
        base_scope.where(app_user_id: identity_ids)
          .or(
            base_scope.where(
              original_app_user_id: identity_ids
            )
          )

      if @guest_id.present?
        candidate_scope =
          candidate_scope.or(
            base_scope.where(
              guest_id: @guest_id
            )
          )
      end

      candidates =
        candidate_scope
          .order(updated_at: :desc)
          .to_a

      active_link =
        candidates.find do |link|
          next false unless ACTIVE_STATUSES.include?(
            link.status.to_s
          )

          link.expiration_at.blank? ||
            link.expiration_at.future?
        end

      active = active_link.present?

      Rails.logger.info(
        "[RC_ANON_SUB] guest_subscription_check " \
        "guest_id_present=#{@guest_id.present?} " \
        "app_user_id_present=#{@app_user_id.present?} " \
        "seed_link_id=#{seed_link.id} " \
        "seed_status=#{seed_link.status.inspect} " \
        "seed_app_user_id=#{seed_link.app_user_id.inspect} " \
        "seed_original_app_user_id=#{seed_link.original_app_user_id.inspect} " \
        "identity_count=#{identity_ids.length} " \
        "candidate_count=#{candidates.length} " \
        "active_link_id=#{active_link&.id.inspect} " \
        "active_status=#{active_link&.status.inspect} " \
        "expiration_at=#{active_link&.expiration_at.inspect} " \
        "active=#{active}"
      )

      active
    rescue => e
      Rails.logger.error(
        "[RC_ANON_SUB] guest_subscription_check_failed " \
        "error=#{e.class}: #{e.message}"
      )

      false
    end

    private

    def find_seed_link(base_scope)
      scopes = []

      if @guest_id.present?
        scopes << base_scope.where(
          guest_id: @guest_id
        )
      end

      if @app_user_id.present?
        scopes << base_scope.where(
          app_user_id: @app_user_id
        )

        scopes << base_scope.where(
          original_app_user_id: @app_user_id
        )
      end

      combined_scope =
        scopes.reduce do |combined, scope|
          combined.or(scope)
        end

      combined_scope
        &.order(updated_at: :desc)
        &.first
    end
  end
end