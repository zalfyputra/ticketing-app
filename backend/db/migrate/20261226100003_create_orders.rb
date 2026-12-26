class CreateOrders < ActiveRecord::Migration[8.1]
  def change
    create_table :orders do |t|
      t.references :customer, null: false, foreign_key: { to_table: :users }, index: false
      t.references :event, null: false, foreign_key: true
      t.references :ticket_category, null: false, foreign_key: true
      t.integer :quantity, null: false
      t.bigint :unit_price_idr, null: false
      t.bigint :total_idr, null: false
      t.string :status, null: false, default: "pending"
      t.datetime :expires_at, null: false
      t.string :idempotency_key, null: false
      t.string :payment_reference, null: false, index: { unique: true }
      t.string :payment_url
      t.datetime :paid_at
      t.boolean :needs_refund, null: false, default: false

      t.timestamps

      t.index [ :status, :expires_at ]
      t.index [ :customer_id, :event_id ]
      t.index [ :customer_id, :idempotency_key ], unique: true, where: "status IN ('pending', 'paid')"
      t.check_constraint "quantity > 0", name: "orders_quantity_positive"
    end
  end
end
