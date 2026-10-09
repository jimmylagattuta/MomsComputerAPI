class CreateGiftCodes < ActiveRecord::Migration[7.2]
  def change
    create_table :gift_codes do |t|
      t.string :code, null: false
      t.string :duration, null: false
      t.bigint :redeemed_by_id
      t.datetime :redeemed_at
      t.datetime :expires_at
      t.datetime :revoked_at

      t.timestamps
    end

    add_index :gift_codes, :code, unique: true
    add_index :gift_codes, :redeemed_by_id
  end
end