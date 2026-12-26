class CreateEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :events do |t|
      t.references :organizer, null: false, foreign_key: { to_table: :users }
      t.string :title, null: false
      t.string :event_type, null: false
      t.string :performer
      t.string :venue, null: false
      t.string :city, null: false
      t.datetime :starts_at, null: false
      t.datetime :sale_starts_at, null: false
      t.datetime :sale_ends_at, null: false
      t.string :status, null: false, default: "draft"
      t.integer :max_tickets_per_customer, null: false, default: 4

      t.timestamps
    end
  end
end
