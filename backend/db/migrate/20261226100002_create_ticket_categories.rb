class CreateTicketCategories < ActiveRecord::Migration[8.1]
  def change
    create_table :ticket_categories do |t|
      t.references :event, null: false, foreign_key: true, index: false
      t.string :name, null: false
      t.bigint :price_idr, null: false
      t.integer :quota, null: false
      t.integer :available_count, null: false

      t.timestamps

      t.index [ :event_id, :name ], unique: true
      t.check_constraint "available_count >= 0", name: "ticket_categories_available_count_not_negative"
      t.check_constraint "available_count <= quota", name: "ticket_categories_available_count_within_quota"
      t.check_constraint "price_idr > 0", name: "ticket_categories_price_idr_positive"
    end
  end
end
