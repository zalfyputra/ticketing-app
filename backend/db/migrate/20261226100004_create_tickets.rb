class CreateTickets < ActiveRecord::Migration[8.1]
  def change
    create_table :tickets do |t|
      t.references :order, null: false, foreign_key: true
      t.references :ticket_category, null: false, foreign_key: true
      t.string :code, null: false, index: { unique: true }

      t.timestamps
    end

    add_column :orders, :payment_reversed_at, :datetime
  end
end
