class ZakatSetting < ApplicationRecord
  SUPPORTED_SUBTYPES = %w[cash checking savings].freeze
  NISAB_STANDARDS = %w[gold silver].freeze

  belongs_to :user

  normalizes :currency, with: ->(currency) { currency.strip.upcase }
  validates :assessment_date, :currency, :selected_account_ids, presence: true
  validates :nisab_standard, inclusion: { in: NISAB_STANDARDS }
  validates :nisab_amount, numericality: { greater_than: 0, less_than: 1_000_000_000_000_000 }
  validate :assessment_date_is_not_future
  validate :currency_is_supported
  validate :selected_accounts_are_available

  def self.eligible_accounts(user)
    user.family.accounts.historical.accessible_by(user)
      .where(accountable_type: "Depository", accountable_id: Depository.where(subtype: [ nil, *SUPPORTED_SUBTYPES ]).select(:id))
  end

  def estimate
    ZakatEstimate.new(self).call
  end

  private

    def assessment_date_is_not_future
      errors.add(:assessment_date, "must be today or earlier") if assessment_date && assessment_date > Date.current
    end

    def currency_is_supported
      Money::Currency.new(currency) if currency.present?
    rescue Money::Currency::UnknownCurrencyError
      errors.add(:currency, :inclusion)
    end

    def selected_accounts_are_available
      return if user.nil? || selected_account_ids.blank?

      accounts = self.class.eligible_accounts(user).where(id: selected_account_ids).to_a
      if (selected_account_ids - accounts.map(&:id)).any?
        errors.add(:selected_account_ids, :inclusion)
      end

      shared_ids = accounts.reject { |account| account.owner_id == user.id }.map(&:id)
      declared_ids = Array(full_balance_account_ids)
      if (shared_ids - declared_ids).any?
        errors.add(:full_balance_account_ids, "must confirm full balance ownership for each selected shared account")
      end

      if (declared_ids - shared_ids).any?
        errors.add(:full_balance_account_ids, :inclusion)
      end
    end
end
