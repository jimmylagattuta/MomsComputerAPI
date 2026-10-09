
class GiftCode < ApplicationRecord
  belongs_to :redeemed_by,
             class_name: "User",
             optional: true

  DURATIONS = {
    "5_minutes" => 5.minutes,
    "1_month"   => 1.month,
    "3_months"  => 3.months,
    "6_months"  => 6.months,
    "11_months" => 11.months,
    "12_months" => 12.months
  }.freeze

  validates :code, presence: true, uniqueness: true
  validates :duration, presence: true,
                       inclusion: { in: DURATIONS.keys }

  # A gift may be reserved before RevenueCat confirms activation.
  validates :redeemed_by_id, presence: true, if: :redeemed_at?
  validates :redeemed_by_id, presence: true, if: :redemption_started_at?
  validates :redemption_started_at, presence: true, if: :redeemed_by_id?

  before_validation :generate_code, on: :create

  # Available means never redeemed, never revoked,
  # and not currently reserved for redemption.
  scope :available, -> {
    where(
      redeemed_at: nil,
      revoked_at: nil,
      redemption_started_at: nil
    )
  }

  scope :redeemed, -> {
    where.not(redeemed_at: nil)
  }

  scope :revoked, -> {
    where.not(revoked_at: nil)
  }

  def available?
    redeemed_at.nil? &&
      revoked_at.nil? &&
      redemption_started_at.nil?
  end

  def redeemed?
    redeemed_at.present?
  end

  def revoked?
    revoked_at.present?
  end

  def pending?
    redemption_started_at.present? &&
      redeemed_at.nil?
  end

  def duration_seconds
    DURATIONS.fetch(duration).in_seconds
  end

  def calculate_expiration(from: Time.current)
    from + DURATIONS.fetch(duration)
  end

  private

  def generate_code
    return if code.present?

    loop do
      candidate = "MOM-#{SecureRandom.alphanumeric(12).upcase}"

      unless self.class.exists?(code: candidate)
        self.code = candidate
        break
      end
    end
  end
end
