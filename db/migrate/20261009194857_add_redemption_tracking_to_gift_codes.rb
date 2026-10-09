
class AddRedemptionTrackingToGiftCodes < ActiveRecord::Migration[7.2]
  def change
    add_column :gift_codes, :revenuecat_app_user_id, :string
    add_column :gift_codes, :redemption_started_at, :datetime
    add_column :gift_codes, :grant_status, :string

    add_index :gift_codes, :revenuecat_app_user_id
    add_index :gift_codes, :grant_status
  end
end