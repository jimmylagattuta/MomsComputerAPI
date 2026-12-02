
class User < ApplicationRecord
  has_secure_password

  RESET_PASSWORD_TOKEN_TTL = 30.minutes

  has_one :user_profile, dependent: :destroy
  has_many :devices, -> { order(last_seen_at: :desc) }, dependent: :destroy
  has_many :conversations, dependent: :destroy
  has_many :trusted_contacts, dependent: :destroy
  has_many :escalation_tickets, dependent: :destroy
  has_many :audit_events, dependent: :destroy
  has_many :subscriptions, dependent: :destroy
  has_many :entitlements, dependent: :destroy
  has_many :revenuecat_events, dependent: :nullify
  has_many :subscription_transactions, dependent: :destroy
  has_many :revenuecat_customer_links, dependent: :nullify
  has_many :consent_records, dependent: :destroy
  has_many :support_call_cycles, dependent: :destroy
  has_many :support_call_sessions, dependent: :destroy
  has_many :support_text_cycles, dependent: :destroy
  has_many :support_text_threads, dependent: :destroy
  has_many :support_text_messages, dependent: :nullify

  before_validation :normalize_email

  validates :email, presence: true, uniqueness: { case_sensitive: false }

  def current_support_call_cycle(time = Time.current)
    SupportCallCycleService.current_cycle_for(self, time)
  end

  def support_calls_remaining(time = Time.current)
    current_support_call_cycle(time).calls_remaining
  end

  # Existing paid subscription access.
  def support_subscription_active?
    subscriptions
      .where(status: "active")
      .where(
        "current_period_end IS NULL OR current_period_end > ?",
        Time.current
      )
      .exists?
  end

  # Gift codes grant Premium independently of paid subscriptions.
  # Only successfully confirmed, unexpired gifts count.
  def active_gift_access?
    GiftCode
      .where(
        redeemed_by_id: id,
        grant_status: "confirmed"
      )
      .where(
        "expires_at > ?",
        Time.current
      )
      .exists?
  end

  # Premium can come from either a paid subscription or a gift.
  # An expired gift cannot disable an active paid subscription.
  def premium_access?
    support_subscription_active? || active_gift_access?
  end

  # Administrators and Premium users have unlimited support calls.
  def support_calls_unlimited?
    %w[admin super_admin].include?(role.to_s) || premium_access?
  end

  def active_devices
    devices.where("last_seen_at > ?", 30.days.ago)
  end

  def admin?
    role == "admin"
  end

  def deleted?
    status.to_s == "deleted" || deleted_at.present?
  end

  def delete_account!
    now = Time.current

    deleted_email =
      "deleted-user-#{id}-#{SecureRandom.hex(8)}@deleted.momscomputer.local"

    unusable_password = SecureRandom.alphanumeric(32)

    transaction do
      # Delete Ask Mom AI conversations and their messages.
      # Existing dependent: :destroy associations also remove
      # associated message attachment records.
      conversations.destroy_all

      # Delete Text Mom support threads and their messages.
      # Existing dependent: :destroy associations handle
      # the associated support message records.
      support_text_threads.destroy_all

      # Remove registered mobile devices and push tokens.
      devices.destroy_all if respond_to?(:devices)

      # Anonymize and deactivate the account.
      update!(
        email: deleted_email,
        first_name: nil,
        last_name: nil,
        phone: nil,
        preferred_name: nil,
        preferred_language: nil,
        timezone: nil,
        date_of_birth: nil,
        marketing_opt_in: false,
        phone_verified_at: nil,
        password: unusable_password,
        password_confirmation: unusable_password,
        password_reset_token_digest: nil,
        password_reset_sent_at: nil,
        status: "deleted",
        deleted_at: now
      )
    end

    true
  end

  def generate_password_reset_token!
    raw_token = SecureRandom.urlsafe_base64(32)

    update!(
      password_reset_token_digest: digest_token(raw_token),
      password_reset_sent_at: Time.current
    )

    raw_token
  end

  def clear_password_reset_token!
    update!(
      password_reset_token_digest: nil,
      password_reset_sent_at: nil
    )
  end

  def valid_password_reset_token?(raw_token)
    return false if password_reset_token_digest.blank?
    return false if password_reset_sent_at < RESET_PASSWORD_TOKEN_TTL.ago

    ActiveSupport::SecurityUtils.secure_compare(
      password_reset_token_digest,
      digest_token(raw_token)
    )
  end

  private

  def normalize_email
    self.email = email.to_s.strip.downcase
  end

  def digest_token(raw_token)
    Digest::SHA256.hexdigest(String(raw_token))
  end
end
