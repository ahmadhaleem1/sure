require "test_helper"

class ZakatEstimateTest < ActiveSupport::TestCase
  setup do
    @user = users(:family_admin)
    @account = accounts(:depository)
    @date = Date.current - 30.days
    @settings = @user.create_zakat_setting!(
      selected_account_ids: [ @account.id ],
      assessment_date: @date,
      currency: "USD",
      nisab_standard: "gold",
      nisab_amount: 6000,
      hawl_confirmed: true
    )
  end

  test "requires a gold or silver standard" do
    @settings.nisab_standard = nil
    assert_equal :invalid_settings, @settings.estimate.status

    @settings.update!(nisab_standard: "silver")
    assert_equal "silver", @settings.reload.nisab_standard
  end

  test "requires a declaration for a shared account before including its balance" do
    @account.balances.create!(date: @date, balance: 10_000)
    settings = @settings.dup
    settings.user = users(:family_member)

    assert_equal :invalid_settings, settings.estimate.status
    assert settings.errors[:full_balance_account_ids].present?

    settings.full_balance_account_ids = [ @account.id ]
    settings.save!
    assert_equal 250, settings.reload.estimate.amount
  end

  test "uses the full qualifying balance when it equals or exceeds nisab" do
    balance = @account.balances.create!(date: @date, balance: 6000)
    assert_equal 150, @settings.estimate.amount

    balance.update!(balance: 10_000)
    assert_equal 250, @settings.estimate.amount
  end

  test "reads refreshed history instead of using the current account balance or caching a result" do
    assert_equal :missing_data, @settings.estimate.status

    balance = @account.balances.create!(date: @date, balance: 5000)
    result = @settings.estimate
    assert_equal :below_nisab, result.status
    assert_equal 0, result.amount

    balance.destroy!
    assert_equal :missing_balance, @settings.estimate.rows.first.issue
  end

  test "requires hawl confirmation once nisab is met" do
    @account.balances.create!(date: @date, balance: 10_000)
    @settings.hawl_confirmed = false

    result = @settings.estimate
    assert_equal :hawl_unconfirmed, result.status
    assert_nil result.amount
  end

  test "tracks a backdated transaction through Sure's balance materializer" do
    account = @user.family.accounts.create!(
      owner: @user, name: "Zakat savings", balance: 0, currency: "USD",
      accountable: Depository.new(subtype: "savings")
    )
    @settings.update!(selected_account_ids: [ account.id ])
    account.entries.create!(
      name: "Opening balance", date: @date - 2.days, amount: 5000, currency: "USD",
      entryable: Valuation.new(kind: "opening_anchor")
    )
    Balance::Materializer.new(account, strategy: :forward).materialize_balances
    assert_equal :below_nisab, @settings.estimate.status

    transaction = account.entries.create!(
      name: "Deposit", date: @date - 1.day, amount: -5000, currency: "USD",
      entryable: Transaction.new
    )
    Balance::Materializer.new(account, strategy: :forward).materialize_balances
    assert_equal 250, @settings.estimate.amount

    transaction.update!(amount: -2000)
    Balance::Materializer.new(account, strategy: :forward).materialize_balances
    assert_equal 175, @settings.estimate.amount

    transaction.destroy!
    Balance::Materializer.new(account, strategy: :forward).materialize_balances
    assert_equal :below_nisab, @settings.estimate.status
  end

  test "uses the assessment date for currency conversion and flags an unavailable rate" do
    @settings.currency = "EUR"
    @account.balances.create!(date: @date, balance: 10_000)
    ExchangeRate.expects(:find_or_fetch_rate).with(from: "USD", to: "EUR", date: @date)
      .twice.returns(nil, ExchangeRate.new(rate: 0.8))
    result = @settings.estimate
    assert_equal :missing_exchange_rate, result.rows.first.issue
    assert_nil result.amount

    assert_equal 200, @settings.estimate.amount
  end

  test "rejects accounts outside the user's scope and unsupported account types" do
    [ users(:family_member), users(:empty) ].each do |user|
      settings = @settings.dup
      settings.user = user
      settings.selected_account_ids = [ accounts(:connected).id ]
      result = settings.estimate
      assert_equal :invalid_settings, result.status
      assert_empty result.rows
    end

    @settings.selected_account_ids = [ accounts(:investment).id ]
    assert_equal :invalid_settings, @settings.estimate.status
  end
end
