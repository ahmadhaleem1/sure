class AddRuleInputsToZakatSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :zakat_settings, :nisab_standard, :string
    add_column :zakat_settings, :full_balance_account_ids, :uuid, array: true, default: [], null: false
  end
end
