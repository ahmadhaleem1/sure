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
      nisab_amount: 6000,
      hawl_confirmed: true
    )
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
