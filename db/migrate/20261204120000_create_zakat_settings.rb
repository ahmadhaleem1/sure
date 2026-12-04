class CreateZakatSettings < ActiveRecord::Migration[8.1]
  def change
    create_table :zakat_settings, id: :uuid do |t|
      t.references :user, type: :uuid, null: false, index: { unique: true }, foreign_key: { on_delete: :cascade }
      t.uuid :selected_account_ids, array: true, default: [], null: false
      t.date :assessment_date, null: false
      t.string :currency, null: false
      t.decimal :nisab_amount, precision: 19, scale: 4, null: false
      t.boolean :hawl_confirmed, default: false, null: false
      t.timestamps
    end
  end
end
