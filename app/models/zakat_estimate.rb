class ZakatEstimate
  RATE = BigDecimal("0.025")
  Row = Data.define(:account, :balance, :eligible_amount, :issue)
  Result = Data.define(:status, :rows, :eligible_total, :amount, :rate)

  def initialize(settings)
    @settings = settings
  end

  def call
    return result(:invalid_settings) unless @settings.valid?

    accounts = ZakatSetting.eligible_accounts(@settings.user)
      .where(id: @settings.selected_account_ids).alphabetically.to_a
    return result(:invalid_settings) unless accounts.size == @settings.selected_account_ids.uniq.size
    if accounts.any? { |account| account.owner_id != @settings.user_id && !Array(@settings.full_balance_account_ids).include?(account.id) }
      return result(:invalid_settings)
    end

    balances = Balance.where(account_id: accounts.map(&:id), date: @settings.assessment_date)
      .index_by { |balance| [ balance.account_id, balance.currency ] }
    rows = accounts.map { |account| row_for(account, balances[[ account.id, account.currency ]]) }
    return result(:missing_data, rows: rows) if rows.any?(&:issue)

    total = rows.sum(&:eligible_amount)
    return result(:below_nisab, rows: rows, total: total, amount: 0.to_d) if total < @settings.nisab_amount
    return result(:hawl_unconfirmed, rows: rows, total: total) unless @settings.hawl_confirmed?

    amount = Money.new(total * RATE, @settings.currency).for_display.amount
    result(:estimated, rows: rows, total: total, amount: amount)
  end

  private

    def row_for(account, balance)
      return Row.new(account, nil, nil, :missing_balance) if balance.nil?

      amount = [ balance.balance, 0.to_d ].max
      if amount.positive?
        amount = Money.new(amount, balance.currency)
          .exchange_to(@settings.currency, date: @settings.assessment_date).amount
      end
      Row.new(account, balance, amount, nil)
    rescue Money::ConversionError
      Row.new(account, balance, nil, :missing_exchange_rate)
    end

    def result(status, rows: [], total: nil, amount: nil)
      Result.new(status, rows, total, amount, RATE)
    end
end
